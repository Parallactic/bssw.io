# frozen_string_literal: true

# per-request state (e.g. the RebuildStatus), reset between requests
class Current < ActiveSupport::CurrentAttributes
  attribute :rebuild_status
end
