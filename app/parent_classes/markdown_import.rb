# frozen_string_literal: true

# process markdown into content for site
class MarkdownImport < GithubImport
  require 'csv'
  self.abstract_class = true

  scope :displayed, lambda {
    where("#{table_name}.rebuild_id = ?", RebuildStatus.display_rebuild_id)
  }

  def update_links_and_images
    return if content.blank?

    doc = Nokogiri::HTML.parse(content, nil, 'UTF-8')
    MarkdownUtility.update_links(doc)
    MarkdownUtility.update_images(doc)
    html = doc.to_html.to_s
    update!(content: html) unless content == html
  end

  # metadata lives in HTML comments like <!--- Topics: Foo, Bar ---> ; split into
  # alternating key/value strings for update_associates
  def update_taxonomy(doc, rebuild)
    return unless doc

    vals = doc.xpath('//comment()').flat_map { |comment| comment.text.split(/:|\n/) }
    update_associates((vals - ['-']).reject(&:blank?), rebuild)
  end

  def update_associates(array, _rebuild)
    array.each_cons(2) do |string, names|
      method = "add_#{string.strip}".downcase.tr(' ', '_')
      new_names = CSV.parse(names.gsub(/,\s+"/, ',"'), liberal_parsing: true).first
      case method
      when 'add_track'
        try(:add_track, names)
      when 'add_topics'
        save if new_record?
        try(:add_topics, new_names)
      else
        send(method, new_names.join) if respond_to?(method, true)
      end
    end
  end

  def add_opengraph_image(val)
    update(open_graph_image_tag: MarkdownUtility.modified_path(val))
  end

  def add_rss_update(val)
    update(rss_date: Chronic.parse(val))
  end

  def add_slug(val)
    self.custom_slug = val.downcase.strip
    save
  end

  def add_alias(val)
    self.alias = val.downcase.strip
    save
  end

  def add_aggregate(val)
    update(aggregate: val) if has_attribute?(:aggregate)
  end

  def add_publish(val)
    update(publish: val.strip.downcase.match?('yes'))
  end

  def add_pinned(val)
    update(pinned: true) if val.downcase.match('y') && has_attribute?(:pinned)
  end

  def update_date(doc)
 pp(update_date_h4s: doc.css('h4').map(&:text), has_published_at: has_attribute?('published_at'))

    return unless has_attribute?('published_at')

    node = doc.css('h4').find { |h| h.text.downcase.include?('publication date') }
    return unless node

    # date = Chronic.parse(node.content.split(':').last)
    # update(published_at: date)
    # node.try(:remove)
date = Chronic.parse(node.content.split(':').last)
ok = update(published_at: date)
pp(parsed: date, saved: ok, errors: errors.full_messages, now: published_at)
node.try(:remove)
        
  end

  def dates(doc, rebuild)
    update_date(doc)
    return if !has_attribute?(:published_at) || is_a?(Event) || published_at.present?

    update_published(rebuild)
  end

  # no publication date in the file: use the date of its latest commit in the content repo
  def update_published(rebuild)
    latest = GithubImporter.github.commits(GithubImporter.content_repo, rebuild.content_branch,
                                           path: "/#{path}", per_page: 1).first
    update(published_at: latest&.commit&.author&.date)
  end

  def add_topics(names)
    found = names.filter_map do |top_name|
      next if top_name.blank?

      Topic.from_name(top_name.strip.delete_prefix('"').delete_suffix('"'), rebuild_id)
    end

    new_topics = found.uniq - topics.to_a
    topics << new_topics if new_topics.any?
  end

  def add_track(names)
    names.split(',').each do |name|
      tracks << Track.from_name(name.strip.delete_prefix('"').delete_suffix('"'), rebuild_id)
    end
  end

  def basic?
    is_a?(WhatIs) || is_a?(HowTo)
  end
end
