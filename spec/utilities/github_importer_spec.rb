# frozen_string_literal: true

require 'rails_helper'
require 'socket'

RSpec.describe GithubImporter do
  # Minimal HTTP server on localhost so stream_to_file exercises real Net::HTTP
  # without touching GitHub. Serves every request with the given status/body.
  def with_http_server(status:, body:)
    server = TCPServer.new('127.0.0.1', 0)
    thread = Thread.new { serve(server, status, body) }
    yield "http://127.0.0.1:#{server.addr[1]}/archive.tar.gz"
  ensure
    server&.close
    thread&.kill
  end

  def serve(server, status, body)
    loop do
      client = server.accept
      while (line = client.gets) && line != "\r\n"; end # drain request headers
      client.write("HTTP/1.1 #{status}\r\nContent-Length: #{body.bytesize}\r\n" \
                   "Content-Type: application/octet-stream\r\nConnection: close\r\n\r\n")
      client.write(body)
      client.close
    end
  rescue IOError
    nil # server closed
  end

  # Runs the block with stdout captured; returns what was printed.
  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end

  let(:cache_dir) { Rails.root.join("tmp/spec_github_archives_#{Process.pid}") }
  let(:body) { Random.bytes(3_000_000) } # big enough to arrive in several chunks

  before { allow(described_class).to receive(:archive_cache_dir).and_return(cache_dir) }
  after { FileUtils.rm_rf(cache_dir) }

  describe '.stream_to_file' do
    let(:target) { cache_dir.join('out.tar.gz') }

    before { FileUtils.mkdir_p(cache_dir) }

    describe 'on success' do
      subject(:printed) do
        with_http_server(status: '200 OK', body: body) do |url|
          capture_stdout { described_class.stream_to_file(url, target) }
        end
      end

      before { printed }

      it 'reports the status and size' do
        expect(printed).to match(/Status: 200, size: 3 MB/)
      end

      it 'writes the response body to the file' do
        expect(File.binread(target)).to eq(body)
      end
    end

    describe 'on a non-2xx response' do
      subject(:error) do
        with_http_server(status: '404 Not Found', body: 'nope') do |url|
          capture_stdout { described_class.stream_to_file(url, target) }
        end
        nil
      rescue StandardError => e
        e
      end

      before { error }

      it 'raises' do
        expect(error).to be_a(Net::HTTPClientException)
      end

      it 'writes nothing' do
        expect(File).not_to exist(target)
      end
    end
  end

  describe '.download_archive' do
    let(:sha) { 'abc123' }
    let(:path) { cache_dir.join("repo-main-#{sha}.tar.gz") }
    let(:client) { instance_double(Octokit::Client) }
    let(:repo) { Rails.application.credentials[:github][:repo] }

    before { allow(described_class).to receive(:github).and_return(client) }

    describe 'on success' do
      before do
        with_http_server(status: '200 OK', body: body) do |url|
          allow(client).to receive(:archive_link).with(repo, ref: sha).and_return(url)
          capture_stdout { described_class.download_archive(sha, path) }
        end
      end

      it 'downloads the archive for the sha into the path' do
        expect(File.binread(path)).to eq(body)
      end

      it 'leaves no partial file' do
        expect(Dir.glob(cache_dir.join('*.part'))).to be_empty
      end
    end

    describe 'when the download fails' do
      subject(:error) do
        with_http_server(status: '500 Internal Server Error', body: 'boom') do |url|
          allow(client).to receive(:archive_link).and_return(url)
          capture_stdout { described_class.download_archive(sha, path) }
        end
        nil
      rescue StandardError => e
        e
      end

      before { error }

      it 'raises' do
        expect(error).to be_a(Net::HTTPFatalError)
      end

      it 'leaves no archive' do
        expect(File).not_to exist(path)
      end

      it 'cleans up the partial file' do
        expect(Dir.glob(cache_dir.join('*.part'))).to be_empty
      end
    end
  end

  describe '.cached_archive' do
    let(:path) { cache_dir.join('repo-main-new.tar.gz') }

    before { FileUtils.mkdir_p(cache_dir) }

    describe 'when the archive is already cached' do
      subject(:result) { described_class.cached_archive('main', 'new') }

      before do
        File.write(path, 'cached')
        allow(described_class).to receive(:download_archive)
        result
      end

      it 'returns the cached archive' do
        expect(result).to eq(path)
      end

      it 'does not download' do
        expect(described_class).not_to have_received(:download_archive)
      end
    end

    describe 'downloads on a miss and drops older archives for the same branch only' do
      subject(:result) { described_class.cached_archive('main', 'new') }

      let(:stale) { cache_dir.join('repo-main-old.tar.gz') }
      let(:other_branch) { cache_dir.join('repo-preview-old.tar.gz') }

      before do
        [stale, other_branch].each { |f| File.write(f, 'x') }
        allow(described_class).to receive(:download_archive) { |_sha, p| File.write(p, 'fresh') }
        result
      end

      it 'caches the archive' do
        expect(result).to eq(path)
      end

      it 'downloaded' do
        expect(described_class).to have_received(:download_archive).with('new', path)
      end

      it 'has a fresh file' do
        expect(File.read(path)).to eq('fresh')
      end

      it 'deleted the stale version' do
        expect(File).not_to exist(stale)
      end

      it 'has another branch' do
        expect(File).to exist(other_branch)
      end
    end
  end
end
