# frozen_string_literal: true

# created each time we run the GH import
class Rebuild < ApplicationRecord
  default_scope { order(created_at: 'desc') }
  has_many :site_items
  after_create :set_location
  attr_accessor :processed_files

  def set_location
    return if ip.blank?

    update(
      location: Geocoder.search(ip).try(:first).try(:data).try(:[], 'city')
    )
  end

  def self.in_progress
    !Rebuild.where('started_at > ?', 10.minutes.ago).to_a.select { |rebuild| rebuild.ended_at.blank? }.empty?
  end

  SKIP_PATHS = %w[utils/ test/ docs/].freeze

  def process_file(file)
    full_name = file.full_name
    return if SKIP_PATHS.any? { |s| full_name.include?(s) }

    ActiveRecord::Base.transaction(requires_new: true) do
      resource = process_path(full_name, file.read)
      resource.try(:save) if resource.try(:changed?)
      (@processed_files ||= []) << resource.try(:path)
      print '*'
    end
  rescue StandardError => e
    record_errors(File.basename(full_name), e)
  end

  # Collected in memory during the import (one UPDATE per file was slow);
  # written once by RebuildStatus.complete.
  def processed_files_html
    items = Array(processed_files).compact.map { |path| "<li>#{ERB::Util.h(path)}</li>" }
    "<ul>#{items.join}</ul>"
  end

  def record_errors(file_name, error)
    update(errors_encountered:
             "#{errors_encountered}
                       <h4>#{file_name}:</h4>
                       <h5>#{error}</h5> #{error.backtrace.join('<br />')}<hr />")
  end

  def update_links_and_images
    Rails.logger.debug ">>> displayed blogs: #{SearchResult.displayed.where(type: 'BlogPost').pluck(:id,
                                                                                                    :path).inspect}"
    MarkdownUtility.with_link_cache do
      (SearchResult.where(rebuild_id: id) + Community.where(rebuild_id: id))
        .each(&:update_links_and_images)
    end
  end

  def clean(file_path)
    AuthorUtility.all_custom_info(id, file_path)
    clear_old

    update_links_and_images

    update(names: Author.display_names, unpublished_files: Resource.unpublished_paths(id))
    SearchResult.clear_index!
    SearchResult.displayed.reindex!
    File.delete(file_path)
  end

  # delete records from all but the newest rebuilds (see StaleRecordCleaner)
  def clear_old
    StaleRecordCleaner.new(self).run
  end

  def process_path(path, content)
    case path
    when /Quote/
      Quote.import(content)
    when /Announcements/
      Announcement.import(content, id)
    when /BlogTracks/
      Track.import(content, id)
    else
      process_resource(path, content)
    end
  end

  def process_resource(path, content)
    resource = find_or_create_resource(path)
    print '+'
    resource.parse_and_update(content)
    resource
  end

  def find_or_create_resource(path)
    normalized = GithubImporter.normalized_path(path)
    base       = File.basename(path)
    res        = ResourceTypes.class_for(path)

    @resource_cache ||= {}
    @resource_cache[[res, normalized]] ||= begin
      item = res.find_or_create_by(path: normalized, rebuild_id: id) do |r|
        r.base_path = base # saved in the same INSERT
      end
      # only for pre-existing rows that differ
      item.update(base_path: base) unless item.base_path == base
      item
    end
  end
end
