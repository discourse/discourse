# frozen_string_literal: true

module BulkImport::DiscourseMerge
  module RedirectRules
    def self.entries(namespace)
      # The setting uses a literal pipe between rules, even inside regexes.
      slug = "[^/?#.]+"
      username = "[%[:alnum:]_.-]+"
      no_format = %w[rss json html atom xml md].map { |ext| "(?<!\\.#{ext})" }.join
      share = "(?:\\?u=#{username})?"

      # A numeric /t/42/3 is a reply. Only the three-component form can
      # unambiguously contain both a numeric slug and a reply number.
      patterns = [
        ["t/(?:#{slug}/)?(\\d+)/(\\d+)/?#{share}", 't/\1/\2'],
        ["t/(?!id_for/)(?!external_id/)(?:(?!\\d+/)#{slug}/)?(\\d+)/?#{share}", 't/\1'],
        ["c/(?!(?:#{slug}/)*\\d+/(?:none/)?l/)(?:#{slug}/)*(\\d+)/?", 'c/\1'],
        ["tag/(?:#{slug}/)?(\\d+)/?", 'tag/\1'],
        ["u(?:sers)?/(#{username}#{no_format})/?", 'u/\1'],
        ["g(?:roups)?/(#{username}#{no_format})/?", 'g/\1'],
        ["badges/(\\d+)(?:/#{slug})?/?", 'badges/\1'],
        ["pub/([a-zA-Z0-9_-]+)/?", 'pub/\1'],
      ]
      patterns.map do |pattern, replacement|
        # Normalizer parses /pattern/replacement and requires escaped path separators.
        source = "\\A#{Regexp.escape(namespace)}/#{pattern}\\z".gsub("/", '\/')
        "/#{source}/#{namespace}/#{replacement}"
      end
    end
  end
end
