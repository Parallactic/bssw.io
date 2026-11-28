# frozen_string_literal: true

# join authors / site items with a display name
class Contribution < ApplicationRecord
  belongs_to :author, dependent: :destroy
  belongs_to :site_item, dependent: :destroy

  # link_to escapes the display name (plain text from the markdown) and returns safe HTML
  def link
    ActionController::Base.helpers.link_to(display_name, "/items?author=#{author.slug}", class: 'author')
  end

  def self.clean
    all.find_each do |c|
      c.destroy if c.author.nil? || c.site_item.nil?
    end
  end
end
