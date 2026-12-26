# frozen_string_literal: true

class DiscourseDiff
  MAX_DIFFERENCE = 200
  CLASS_ATTRIBUTE = " class=\""

  def initialize(before, after)
    @before = before
    @after = after
  end

  def inline_html
    inline = []
    block_by_block_diff.each do |block, op_code|
      case op_code
      when :common
        inline << block
      when :add
        inline << add_class_or_wrap_in_tags(block, "ins")
      when :delete
        inline << add_class_or_wrap_in_tags(block, "del")
      when :mod
        diff = ONPDiff.new(tokenize_html(block[0]), tokenize_html(block[1])).diff
        inline << generate_inline_html(diff)
      end
    end

    "<div class=\"inline-diff\">#{inline.join}</div>"
  end

  def side_by_side_html
    left, right = [], []
    block_by_block_diff.each do |block, op_code|
      case op_code
      when :common
        left << block
        right << block
      when :add
        right << add_class_or_wrap_in_tags(block, "ins")
      when :delete
        left << add_class_or_wrap_in_tags(block, "del")
      when :mod
        diff = ONPDiff.new(tokenize_html(block[0]), tokenize_html(block[1])).diff
        deleted, inserted = generate_side_by_side_html(diff)
        left << deleted
        right << inserted
      end
    end

    "<div class=\"revision-content --previous\">#{left.join}</div><div class=\"revision-content --current\">#{right.join}</div>"
  end

  def inline_markdown
    html = +'<div class="raw-diff">'
    each_markdown_row(unified: true) do |operation, previous, current|
      if operation == :common
        html << "<span>#{previous}</span>"
      else
        previous = highlight_lines(previous) if operation == :delete
        current = highlight_lines(current) if operation == :add
        tokenize_line(previous).each { |line| html << "<del>#{line}</del>" }
        tokenize_line(current).each { |line| html << "<ins>#{line}</ins>" }
      end
    end
    html << "</div>"
  end

  def side_by_side_markdown
    table = +'<table class="markdown">'
    each_markdown_row(unified: false) do |operation, previous, current|
      table << "<tr>"
      table << %(<td class="--previous#{" diff-del" if operation == :delete}">#{previous}</td>)
      table << %(<td class="--current#{" diff-ins" if operation == :add}">#{current}</td>)
      table << "</tr>"
    end
    table << "</table>"
  end

  private

  def each_markdown_row(unified:)
    markdown_rows.each do |operation, content|
      case operation
      when :common
        yield operation, content, content
      when :delete
        yield operation, content, ""
      when :add
        yield operation, "", content
      when :replace
        previous, current = render_markdown_pair(content, unified:)
        yield operation, previous, current
      end
    end
  end

  def markdown_rows
    @markdown_rows ||=
      begin
        lines = line_by_line_diff
        rows = []
        i = 0
        while i < lines.size
          text, operation = lines[i]
          following, next_operation = lines[i + 1]
          if (operation == :delete && next_operation == :add) ||
               (operation == :add && next_operation == :delete)
            previous, current = operation == :delete ? [text, following] : [following, text]
            rows << [:replace, markdown_word_diff(previous, current)]
            i += 1
          else
            rows << [operation, text]
          end
          i += 1
        end
        rows
      end
  end

  def markdown_word_diff(previous, current)
    before_tokens = tokenize_markdown(previous)
    after_tokens = tokenize_markdown(current)
    if (before_tokens.size - after_tokens.size).abs > MAX_DIFFERENCE
      before_tokens = tokenize_line(previous)
      after_tokens = tokenize_line(current)
    end
    ONPDiff.new(before_tokens, after_tokens).short_diff
  end

  def block_by_block_diff
    @block_by_block_diff ||=
      begin
        before_html = tokenize_html_blocks(@before)
        after_html = tokenize_html_blocks(@after)
        ONPDiff.new(before_html, after_html).paragraph_diff
      end
  end

  def line_by_line_diff
    before_markdown = tokenize_line(CGI.escapeHTML(@before))
    after_markdown = tokenize_line(CGI.escapeHTML(@after))
    ONPDiff.new(before_markdown, after_markdown).short_diff
  end

  def tokenize_line(text)
    text.scan(/\A[\r\n]+|[^\r\n]+[\r\n]*/)
  end

  MARKDOWN_TOKEN_REGEXP = /&(?:lt|gt|amp|quot|#39);|\w+[ \t]*|\W/
  private_constant :MARKDOWN_TOKEN_REGEXP

  def tokenize_markdown(text)
    text.scan(MARKDOWN_TOKEN_REGEXP)
  end

  def tokenize_html_blocks(html)
    Nokogiri::HTML5.fragment(html).search("./*").map(&:to_html)
  end

  def tokenize_html(html)
    HtmlTokenizer.tokenize(html)
  end

  def add_class_or_wrap_in_tags(html_or_text, klass)
    return html_or_text if html_or_text.start_with?("</")

    chevron = html_or_text.index(">")
    return "<#{klass}>#{html_or_text}</#{klass}>" unless html_or_text.start_with?("<") && chevron

    result = html_or_text.dup
    class_index = html_or_text.index(CLASS_ATTRIBUTE)
    if class_index.nil? || class_index > chevron
      return result.insert(chevron, "#{CLASS_ATTRIBUTE}diff-#{klass}\"")
    end

    result.insert(class_index + CLASS_ATTRIBUTE.size, "diff-#{klass} ")
  end

  def generate_inline_html(diff)
    diff.map do |text, op_code|
      next text if op_code == :common

      add_class_or_wrap_in_tags(text, op_code == :delete ? "del" : "ins")
    end
  end

  def generate_side_by_side_html(diff)
    deleted, inserted = [], []
    diff.each do |d|
      case d[1]
      when :common
        deleted << d[0]
        inserted << d[0]
      when :delete
        deleted << add_class_or_wrap_in_tags(d[0], "del")
      when :add
        inserted << add_class_or_wrap_in_tags(d[0], "ins")
      end
    end
    [deleted, inserted]
  end

  def render_markdown_pair(diff, unified:)
    previous = +""
    current = +""
    diff.each do |text, operation|
      if operation == :common
        previous << text
        current << text
      else
        target = operation == :delete ? previous : current
        if unified
          target << highlight_lines(text)
        else
          tag = operation == :delete ? "del" : "ins"
          target << "<#{tag}>#{text}</#{tag}>"
        end
      end
    end
    [previous, current]
  end

  # Each line gets its own marker, so highlights cannot span line breaks.
  def highlight_lines(text)
    text.gsub(/[^\r\n]+/) { |line| "<span>#{line}</span>" }
  end

  class HtmlTokenizer < Nokogiri::XML::SAX::Document
    attr_accessor :tokens

    def initialize
      @tokens = []
    end

    def self.tokenize(html)
      me = new
      parser = Nokogiri::HTML4::SAX::Parser.new(me, Encoding::UTF_8)
      parser.parse("<html><body>#{html}</body></html>")
      me.tokens
    end

    USELESS_TAGS = %w[html body]
    def start_element(name, attributes = [])
      return if USELESS_TAGS.include?(name)
      attrs = attributes.map { |a| " #{a[0]}=\"#{CGI.escapeHTML(a[1])}\"" }.join
      @tokens << "<#{name}#{attrs}>"
    end

    AUTOCLOSING_TAGS = %w[area base br col embed hr img input meta]
    def end_element(name)
      return if USELESS_TAGS.include?(name) || AUTOCLOSING_TAGS.include?(name)
      @tokens << "</#{name}>"
    end

    def characters(string)
      return @tokens[-1] << string if string.blank? && @tokens.last&.start_with?("<")

      @tokens.concat string.scan(/\W|\w+[ \t]*/).map { |x| CGI.escapeHTML(x) }
    end
  end
end
