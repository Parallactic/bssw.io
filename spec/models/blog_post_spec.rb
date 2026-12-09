# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogPost, type: :model do
  let(:content) do
    "# Foo \n#### Publication date: Jan 1, 2017
\n#### Contributed by [Jane Doe](https://github.com)\n \n bar
\n
\n
**Hero Image**
- ![fo](image.jpg) [bloo bloo]
\n
\n
<!--
Topics: \"First Qutoe\", Foo, Bar, \"Quoted, Topic\", \"End Quo\"
Categories: Blah Blah
Track: Deep dive, community
Publish: true

-->"
  end

  let(:res) { Rebuild.create.find_or_create_resource('Blog/FooPost.md') }

  before do
    r = Rebuild.create
    RebuildStatus.create(display_rebuild_id: r.id)
    FactoryBot.create(:category, name: 'Better Blah Blah')
    res.parse_and_update(content)
  end

  it 'reads the publication date from the h4' do
    expect(res.published_at&.to_date).to eq Date.new(2017, 1, 1)
  end

  describe 'slugs for duplicate titles' do
    let(:rebuild) { FactoryBot.create(:rebuild) }
    let(:title)   { 'Thank You from the BSSw.io Editorial Team!' }
    let(:plain)   { 'thank-you-from-the-bssw-io-editorial-team' }

    def post_on(date, in_rebuild: rebuild)
      FactoryBot.create(:blog_post, name: title, rebuild: in_rebuild,
                                    published_at: date && Time.zone.parse(date))
    end

    it 'adds the publication date to a duplicate title, the same way every rebuild' do
      2.times do
        r = FactoryBot.create(:rebuild)
        post_on('2025-11-27', in_rebuild: r)
        expect(post_on('2026-11-26', in_rebuild: r).slug).to eq "#{plain}-2026-11-26"
      end
    end

    it 'falls back to a UUID when there is no date to add' do
      post_on('2025-11-27')
      expect(post_on(nil).slug).to match(/\A#{plain}-\h{8}-(\h{4}-){3}\h{12}\z/)
    end

    it 'uses the plain title in a different rebuild' do
      post_on('2025-11-27')
      expect(post_on('2026-11-26', in_rebuild: FactoryBot.create(:rebuild)).slug).to eq plain
    end

    it 'prefers a custom slug' do
      post = FactoryBot.create(:blog_post, name: title, rebuild:, custom_slug: 'thanks-2026')
      expect(post.slug).to eq 'thanks-2026'
    end
  end

  it 'gets content' do
    expect(res.content).to match 'bar'
  end

  it 'gets quoted topics' do
    expect(res.topics.map(&:name)).to include('Quoted, Topic')
  end

  it 'gets quoted topics at end of list' do
    expect(res.topics.map(&:name)).to include('End Quo')
  end

  it 'gets quoted topic at beginning of list' do
    expect(res.topics.map(&:name)).to include('First Qutoe')
  end

  it 'gets categories' do
    expect(res.categories).not_to be_empty
  end

  it 'gets authors' do
    expect(res.authors.map(&:last_name).to_s).to match 'Doe'
  end

  it 'gets caption' do
    expect(res.hero_image_caption).not_to be_nil
  end

  it 'gets tracks' do
    expect(res.tracks.size).to eq 2
  end
end
