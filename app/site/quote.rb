# frozen_string_literal: true

# Quotes for rotating selection
class Quote < ApplicationRecord
  belongs_to :rebuild
  scope :displayed, lambda {
                      where("#{table_name}.rebuild_id = ?", RebuildStatus.displayed_rebuild)
                    }

  # each list item is "quote text -- author"
  def self.import(content)
    rebuild_id = RebuildStatus.first.in_progress_rebuild_id
    GithubImporter.parse_html_from(content).css('li').each do |elem|
      list = elem.content.split('--')
      next if list.first.blank? || list.last.blank?

      find_or_create_by(text: list.first, author: list.last, rebuild_id:)
    end
  end
end
