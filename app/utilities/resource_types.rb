# frozen_string_literal: true

# Which class an imported markdown file becomes, based on its path in the content repo.
# The first matching pattern wins, so more specific paths come before general ones;
# anything that matches nothing is a Page.
module ResourceTypes
  def self.file_structure # rubocop:disable Metrics/MethodLength
    {
      'CuratedContent/WhatIs' => WhatIs,
      'CuratedContent/WhatAre' => WhatIs,
      'CuratedContent/HowTo' => HowTo,
      'Articles/WhatIs' => WhatIs,
      'Articles/WhatAre' => WhatIs,
      'Articles/HowTo' => HowTo,
      'Site/Topic' => Category,
      '/People/' => Fellow,
      'Site/Communities/..+.md' => Community,
      'Site/' => Page,
      'Events' => Event,
      'Blog/' => BlogPost,
      'Articles/' => Resource,
      'CuratedContent/' => Resource
    }
  end

  def self.class_for(path)
    matcher = matchers.find { |regex, _| regex.match?(path) }
    matcher ? matcher.last : Page
  end

  def self.matchers
    @matchers ||= file_structure.map { |expr, klass| [Regexp.new(expr), klass] }
  end
end
