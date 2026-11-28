# frozen_string_literal: true

# methods that apply to all the stuff imported from GitHub
class GithubImport < ApplicationRecord
  self.abstract_class = true

  def parse_and_update(content)
    content_string = content.dup.force_encoding('UTF-8').encode!
    doc = GithubImporter.parse_html_from(content_string)
    update_from_content(doc, rebuild)
    self
  end

  def update_from_content(doc, rebuild)
    print '?'
    transaction do
      title_chunk = MarkdownUtility.get_title_chunk(doc)
      dates(doc, rebuild)
      update_author(doc.at("h4:contains('Contributed')"), rebuild_id) unless is_a?(Page)
      update_taxonomy(doc, rebuild)
      store_body_and_name(doc, title_chunk)
    end
    print '/'
  end

  # what's left of the page (after the steps above removed their parts) becomes the content
  def store_body_and_name(doc, title_chunk)
    self.content = doc.css('body').to_s + "\n<!-- file path: #{path} -->"
    self.name    = title_chunk.try(:strip)
    save
  end

  def snippet
    pars = Nokogiri::HTML.parse(content, nil, 'UTF-8')
    pars.css('p').reject { |par| par.content.blank? }.try(:first).try(:to_xml).try(:html_safe)
  end

  def main
    pars = Nokogiri::HTML.parse(content, nil, 'UTF-8')
    pars.css('p').reject { |par| par.content.blank? }.try(:first).try(:remove)
    pars.try(:to_xml).try(:html_safe)
  end

  def update_author(node, rebuild)
    return unless node && respond_to?('authors')

    auths = AuthorUtility.make_from_data(node, rebuild)

    pairs = auths.select { |auth| auth.first.is_a?(Author) }

    transaction do # one commit for all of this item's authors
      pairs.each do |author, display_name|
        contributions.create!(author: author, display_name: display_name.strip)
      end
    end

    node.try(:remove)
  end
end
