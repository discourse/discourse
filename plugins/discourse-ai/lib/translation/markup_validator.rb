# frozen_string_literal: true

module DiscourseAi
  module Translation
    # Compares the markup of a raw text with the markup of its translation.
    # Prose is expected to change, but images, links, BBCode tags and code
    # fences should survive untouched. This is a deliberately cheap, regex-only
    # check: it does not cook either text.
    class MarkupValidator
      MARKDOWN_IMAGE = /!\[[^\]]*\]\(\s*<?([^\s)>]+)/
      HTML_IMAGE = /<img\b[^>]*?\ssrc\s*=\s*["']?([^"'\s>]+)/i
      IMAGES = [MARKDOWN_IMAGE, HTML_IMAGE].freeze

      # ASCII only, so a URL starts and ends where CJK text without spaces does
      URL = %r{(?<![A-Za-z0-9])(?:https?|upload)://[A-Za-z0-9\-._~:/?#@!$&*+,;=%]+}
      TRAILING_PUNCTUATION = /[.,;:!?]+\z/

      # the lookahead skips Markdown links such as [quote](https://example.com)
      BBCODE_OPEN = /\[([a-z][a-z0-9-]*)(?:[ =][^\]\n]*)?\](?!\()/i
      BBCODE_CLOSE = %r{\[/([a-z][a-z0-9-]*)\]}i
      # tags that are valid without a closing tag
      STANDALONE_TAGS = %w[date date-range].freeze
      # tags whose attributes are identifiers rather than prose, so the whole
      # opening tag has to match
      VERBATIM_TAGS = %w[quote date date-range].freeze

      CODE_FENCE = /^[ \t]*(?:```|~~~)/

      LABELS = {
        image: "image",
        link: "link",
        bbcode: "BBCode tag",
        code_fence: "code block fence",
      }.freeze
      MAX_ELEMENT_LENGTH = 200

      # Returns a list of human (and LLM) readable mismatches, empty when the
      # translation kept the markup of the source.
      def self.issues(source, translation)
        source = source.to_s
        translation = translation.to_s
        tags = closing_tags(source) | closing_tags(translation) | STANDALONE_TAGS
        expected = elements(source, tags)
        found = elements(translation, tags)

        (expected.keys | found.keys).filter_map do |element|
          next if expected[element] == found[element]

          kind, text = element
          "#{LABELS[kind]} #{text.truncate(MAX_ELEMENT_LENGTH)}: " \
            "expected #{expected[element]}, found #{found[element]}"
        end
      end

      def self.elements(text, tags)
        counts = Hash.new(0)

        IMAGES.each { |pattern| text.scan(pattern) { |(url)| counts[[:image, url]] += 1 } }

        text
          .gsub(Regexp.union(IMAGES), " ")
          .scan(URL) { |url| counts[[:link, url.sub(TRAILING_PUNCTUATION, "")]] += 1 }

        text.scan(BBCODE_OPEN) do |(name)|
          name = name.downcase
          next if tags.exclude?(name)

          tag = VERBATIM_TAGS.include?(name) ? Regexp.last_match[0] : "[#{name}]"
          counts[[:bbcode, tag]] += 1
        end
        text.scan(BBCODE_CLOSE) { |(name)| counts[[:bbcode, "[/#{name.downcase}]"]] += 1 }

        fences = text.scan(CODE_FENCE).size
        counts[[:code_fence, "```"]] = fences if fences > 0

        counts
      end
      private_class_method :elements

      # Only names that are closed somewhere are treated as BBCode, which keeps
      # bracketed prose such as "[note]" or "[x]" out of the comparison.
      def self.closing_tags(text)
        text.scan(BBCODE_CLOSE).map { |(name)| name.downcase }
      end
      private_class_method :closing_tags
    end
  end
end
