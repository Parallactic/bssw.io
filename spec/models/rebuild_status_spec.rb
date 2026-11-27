# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RebuildStatus, type: :model do
  it 'has the code branch set by the suite setup, as deploy would' do
    expect(described_class.code_branch).to eq TEST_CODE_BRANCH
  end

  it 'stores the code branch on the status record' do
    described_class.code_branch = 'some-feature'
    expect(described_class.first.reload.code_branch).to eq 'some-feature'
  end

  it 'keeps the code branch when a rebuild starts' do
    described_class.start(Rebuild.create, 'preview')
    expect(described_class.code_branch).to eq TEST_CODE_BRANCH
  end

  describe '.complete' do
    let(:rebuild) { Rebuild.create }
    let(:file_path) { Rails.root.join("tmp/spec_rebuild_#{Process.pid}.tar.gz") }

    before do
      FileUtils.touch(file_path)
      allow(SiteItem).to receive(:clean)
      allow(rebuild).to receive(:clean)
      rebuild.processed_files = ['Articles/a.md', nil, 'Blog/b&c.md']
      described_class.complete(rebuild, file_path)
    end

    after { FileUtils.rm_f(file_path) }

    it 'saves the processed file list as html' do
      expect(rebuild.reload.files_processed).to eq '<ul><li>Articles/a.md</li><li>Blog/b&amp;c.md</li></ul>'
    end
  end
end
