# frozen_string_literal: true

# Deletes everything that belongs to rebuilds other than the newest five (plus the current one),
# along with rows that never got a rebuild. Children and join rows go first, while their parents
# still exist, then one DELETE per parent table. Used by Rebuild#clear_old after each import.
class StaleRecordCleaner
  PARENT_CLASSES = [SearchResult, Topic, Community, Category, Announcement, Quote, FeaturedPost, Page].freeze
  KEEP_COUNT = 5

  def initialize(rebuild)
    @rebuild = rebuild
  end

  def run
    keep_ids = kept_rebuild_ids
    @stale = ->(klass) { klass.where.not(rebuild_id: keep_ids).or(klass.where(rebuild_id: nil)) }

    Rebuild.transaction do
      delete_event_dates
      delete_item_children
      delete_join_rows
      delete_parents(keep_ids)
    end

    Contribution.clean
  end

  private

  def kept_rebuild_ids
    (Rebuild.order(created_at: :desc).limit(KEEP_COUNT).pluck(:id) + [@rebuild.id]).uniq
  end

  # SearchResult covers every item type (Author, Fellow, Event, ...)
  def stale_items = @stale.call(SearchResult).select(:id)

  def delete_event_dates
    stale_events = @stale.call(Event).select(:id)
    stale_dates = AdditionalDate.where(event_id: stale_events).select(:id)
    AdditionalDateValue.where(additional_date_id: stale_dates).delete_all
    AdditionalDate.where(event_id: stale_events).delete_all
  end

  def delete_item_children
    FellowLink.where(fellow_id: stale_items).delete_all
    Contribution.where(site_item_id: stale_items).or(Contribution.where(author_id: stale_items)).delete_all
  end

  def delete_parents(keep_ids)
    PARENT_CLASSES.each { |klass| @stale.call(klass).delete_all }
    Rebuild.where.not(id: keep_ids).delete_all
  end

  def delete_join_rows
    conn = ActiveRecord::Base.connection
    %w[site_items_topics site_items_tracks].each do |table|
      conn.execute("DELETE FROM #{table} WHERE site_item_id IN (#{stale_items.to_sql})")
    end
    conn.execute("DELETE FROM site_items_topics WHERE topic_id IN (#{@stale.call(Topic).select(:id).to_sql})")
  end
end
