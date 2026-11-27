# frozen_string_literal: true

# Events e.g. conferences
class Event < SiteItem
  include Dateable
  has_many :additional_dates, dependent: :destroy, inverse_of: :event
  has_many :additional_date_values, -> { order(date: :asc) }, through: :additional_dates

  DATE_MARKERS = ['Date', ' date', 'Deadline', '[date]', 'deadline'].freeze

  # past: events with a date before today, most recent first
  # upcoming: events with a date today or later, soonest first
  scope :past, -> { by_date('<', 'MAX', 'DESC') }
  scope :upcoming, -> { by_date('>=', 'MIN', 'ASC') }

  # One row per event (so LIMIT/pagination counts events, not dates), sorted by
  # the event's latest (MAX) or earliest (MIN) date on that side of today.
  def self.by_date(comparison, aggregate, direction)
    sort_date = "#{aggregate}(additional_date_values.date) AS sort_date"
    dates = AdditionalDateValue.joins(:additional_date)
                               .where("additional_date_values.date #{comparison} ?", Time.zone.today)
                               .group('additional_dates.event_id')
                               .select("additional_dates.event_id, #{sort_date}")
    joins("INNER JOIN (#{dates.to_sql}) event_dates ON event_dates.event_id = #{quoted_table_name}.id")
      .order(Arel.sql("event_dates.sort_date #{direction}, #{quoted_table_name}.id #{direction}"))
  end

  def next_date
    all_date_values.select { |v| v.date && v.date >= Time.zone.today }.min_by(&:date)
  end

  def prev_date
    additional_dates.reject { |d| d.label.to_s.include?('End ') }
                    .flat_map(&:additional_date_values)
                    .select { |v| v.date && v.date < Time.zone.today }
                    .max_by(&:date)
  end

  def start_date = labeled_date('Start ')
  def end_date = labeled_date('End ')

  def start_at
    start_date.try(:additional_date_values).try(:first).try(:date)
  end

  def end_at
    end_date.try(:additional_date_values).try(:first).try(:date)
  end

  def update_from_content(doc, rebuild)
    update_details(doc)
    overview = doc.at("p:contains('Overview')")
    overview&.remove
    super(doc, rebuild)
  end

  def special_additional_dates
    ids = additional_dates.where.not('label LIKE ?', '%Start %').where.not('label LIKE ?', '%End %').ids
    additional_date_values.where(additional_date_id: ids)
  end

  private

  # the Start/End date, from memory if the dates are already loaded (avoids a query per event)
  def labeled_date(word)
    return additional_dates.find { |d| d.label.include?(word) } if additional_dates.loaded?

    additional_dates.where('label LIKE ?', "%#{word}%").first
  end

  def update_details(doc)
    %w[location organizers].each do |method|
      node = doc.at("li:contains('#{method.titleize}')")
      send("#{method}=", node.text.split(':').last) if node
      node.try(:remove)
    end
    do_website(doc.at("li:contains('Website')")) if doc.at("li:contains('Website')")
    update_dates(doc)
    doc.at("strong:contains('Description')").try(:remove)
  end

  def do_website(node)
    link = node.at('a')
    if link
      label = link.text.strip
      label = nil if label.blank? || label == link['href'] || label.match?(%r{\A(https?:)?//|\Awww\.}i)
      update(website_label: label, website: link['href'])
    end
    node.try(:remove)
  end

  def update_dates(doc)
    get_date_nodes(doc).each do |date_node|
      text = date_node.text.split(':')

      process_dates(text.last, text.first) if text.last
      date_node.try(:remove)
    end
    fix_end_year(start_date, end_date)
  end

  def get_date_nodes(doc)
    list = doc.at('ul')
    return [] unless list

    DATE_MARKERS.flat_map { |marker| list.css("li:contains('#{marker}')").to_a }
  end

  def process_dates(date_text, label_text)
    dates = if date_text.match(/\d{1,2}-\d{1,2}-\d{2,4}/)
              date_text.split('- ')
            else
              date_text.split('-')
            end
    label_text = CGI.escapeHTML(CGI.unescapeHTML(label_text))
    if dates.size > 1
      AdditionalDate.do_multiple_dates(dates, label_text, self)
    else
      AdditionalDate.make_date(label_text, date_text, self)
    end
  end

  def all_date_values
    additional_dates.flat_map(&:additional_date_values)
  end
end
