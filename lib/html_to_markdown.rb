# frozen_string_literal: true

class HtmlToMarkdown
  def initialize(html, opts = {})
    @opts = opts
    @within_html_block = false

    # we're only interested in <body>
    @doc = Nokogiri.HTML5(html).at("body")

    remove_not_allowed!(@doc)
    remove_hidden!(@doc)
    nest_sibling_lists!(@doc)
    hoist_line_breaks!(@doc)
    remove_whitespaces!(@doc)
  end

  def to_markdown
    traverse(@doc).gsub(/\n{2,}/, "\n\n").strip
  end

  private

  def strip_newlines(string)
    string.gsub(/\n/, " ")&.squeeze(" ")
  end

  def remove_not_allowed!(doc)
    additional_tags = Array(@opts[:additional_allowed_tags])
    doc.traverse do |node|
      node.remove unless VISITORS.key?(node.name) || additional_tags.include?(node.name)
    end
  end

  def remove_hidden!(doc)
    @doc.css("[hidden]").remove
    @doc.css("img[width]").each { |n| n.remove if n["width"].to_i <= 0 }
    @doc.css("img[height]").each { |n| n.remove if n["height"].to_i <= 0 }
  end

  def nest_sibling_lists!(doc)
    doc
      .css("ul > ul, ul > ol, ol > ul, ol > ol")
      .each do |list|
        previous = list.previous_element
        previous.add_child(list) if previous&.name == "li"
      end
  end

  # Hoisting a <br> moves it and its siblings out of every inline ancestor, so
  # the work grows with nesting depth. Allow each node of the message to be moved
  # this many times on average (far more than real mail needs) so the cost of
  # converting a message tracks its size: once the budget is spent, the remaining
  # line breaks stay inside their inline element.
  MAX_LINE_BREAK_MOVES_PER_NODE = 16

  # When there's a <br> inside an inline element, split the inline element around the <br>
  def hoist_line_breaks!(doc)
    @line_break_move_budget = MAX_LINE_BREAK_MOVES_PER_NODE * doc.xpath(".//node()").size
    hoist_line_breaks_within!(doc)
  end

  # Children first, so each element is split once, around every <br> hoisted into it.
  def hoist_line_breaks_within!(node)
    node.element_children.to_a.each { |child| hoist_line_breaks_within!(child) }

    children = node.children
    return if block?(node) || children.none? { |child| child.name == "br" }
    return if children.size > @line_break_move_budget
    @line_break_move_budget -= children.size

    segments = children.slice_when { |a, b| a.name == "br" || b.name == "br" }.to_a

    segments.each do |segment|
      if segment.first.name == "br"
        node.add_previous_sibling(segment.first)
      else
        clone = node.document.create_element(node.name)
        segment.each { |child| clone.add_child(child) }

        node.add_previous_sibling(clone) if has_content?(clone)
      end
    end

    node.remove
  end

  def has_content?(node)
    node.children.any? { |child| !child.text? || child.text.present? }
  end

  # Removes most of the unnecessary white spaces for better markdown conversion
  # Loosely based on the CSS' White Space Processing Rules (https://www.w3.org/TR/css-text-3/#white-space-rules)
  def remove_whitespaces!(node)
    return true if "pre" == node.name

    node
      .children
      .chunk { |n| is_inline?(n) }
      .each do |inline, nodes|
        if inline
          collapse_spaces!(nodes) && remove_trailing_space!(nodes)
        else
          nodes.each { |n| remove_whitespaces!(n) }
        end
      end
  end

  def is_inline?(node)
    node.text? ||
      ("br" != node.name && node.description&.inline? && node.children.all? { |n| is_inline?(n) })
  end

  def collapse_spaces!(nodes, was_space = true)
    nodes.each do |node|
      if node.text?
        text = String.new

        node.text.chars.each do |c|
          if c[/[[:space:]]/]
            text << " " if !was_space
            was_space = true
          else
            text << c
            was_space = false
          end
        end

        node.content = text
      else
        node.children.each { |n| was_space = collapse_spaces!([n], was_space) }
      end
    end

    was_space
  end

  def remove_trailing_space!(nodes)
    last = nodes[-1]

    if last.text?
      last.content = last.content[0...-1] if last.content[-1] == " "
    elsif last.children.present?
      remove_trailing_space!(last.children)
    end
  end

  def traverse(node, within_html_block: false)
    within_html_block_changed = false
    if within_html_block
      within_html_block_changed = true
      @within_html_block = true
    end

    text = node.children.map { |n| visit(n) }.join
    @within_html_block = false if within_html_block_changed
    text
  end

  ALLOWED_IMG_SRCS = %w[http:// https:// www.]

  def allowed_hrefs
    @allowed_hrefs ||=
      begin
        hrefs = SiteSetting.allowed_href_schemes.split("|").map { |scheme| "#{scheme}:" }.to_set
        ALLOWED_IMG_SRCS.each { |src| hrefs << src }
        hrefs << "mailto:"
        hrefs.to_a
      end
  end

  def visit_a(node)
    if node["href"].present? && node["href"].start_with?(*allowed_hrefs)
      "[#{traverse(node)}](#{node["href"]})"
    else
      traverse(node)
    end
  end

  def visit_img(node)
    return if node["src"].blank?

    node["alt"] = strip_newlines(node["alt"]) if node["alt"].present?
    node["title"] = strip_newlines(node["title"]) if node["title"].present?

    if @opts[:keep_img_tags]
      node.to_html
    elsif @opts[:keep_cid_imgs] && node["src"].start_with?("cid:")
      node.to_html
    elsif node["src"].start_with?(*ALLOWED_IMG_SRCS)
      width = node["width"].to_i
      height = node["height"].to_i
      dimensions = "|#{width}x#{height}" if width > 0 && height > 0
      "![#{node["alt"] || node["title"]}#{dimensions}](#{node["src"]})"
    end
  end

  ALLOWED = %w[kbd del ins small big sub sup dl dd dt mark]
  def visit_html(node)
    "<#{node.name}>#{traverse(node, within_html_block: true)}</#{node.name}>"
  end

  def visit_blockquote(node)
    text = traverse(node)
    text.strip!
    text.gsub!(/\n{2,}/, "\n\n")
    text.gsub!(/^/, "> ")
    "\n\n#{text}\n\n"
  end

  def visit_div(node)
    prefix = block?(node.previous_element) ? "" : "\n"
    "#{prefix}#{traverse(node)}\n"
  end

  def visit_p(node)
    "\n\n#{traverse(node)}\n\n"
  end

  TRAVERSABLES = %w[aside font span thead tbody tfoot u center]

  def visit_tt(node)
    "`#{traverse(node)}`"
  end

  def visit_code(node)
    node.ancestors("pre").present? ? traverse(node) : visit_tt(node)
  end

  def visit_pre(node)
    text = traverse(node)
    fence = text["`"] ? "~~~" : "```"
    code = node.at("code")
    code_class = code ? code["class"] : ""
    lang = code_class ? code_class[/lang-(\w+)/, 1] : ""
    "\n\n#{fence}#{lang}\n#{traverse(node)}\n#{fence}\n\n"
  end

  def visit_br(node)
    "\n"
  end

  def visit_hr(node)
    "\n\n---\n\n"
  end

  def visit_abbr(node)
    title = node["title"].presence
    attributes = { title: } if title
    create_element("abbr", traverse(node, within_html_block: true), attributes).to_html
  end

  def visit_acronym(node)
    visit_abbr(node)
  end

  def visit_table(node)
    if (rows = extract_rows(node))
      headers = rows[0].css("td, th")
      text = "| " + headers.map { |td| traverse(td).gsub(/\n/, "<br>") }.join(" | ") + " |\n"
      text << "| " + (["-"] * headers.size).join(" | ") + " |\n"
      rows[1..-1].each do |row|
        text << "| " + row.css("td").map { |td| traverse(td).gsub(/\n/, "<br>") }.join(" | ") +
          " |\n"
      end
      "\n\n#{text}\n\n"
    else
      "<table>\n#{traverse(node, within_html_block: true)}</table>"
    end
  end

  def extract_rows(table)
    return if table.ancestors("table").present?
    return if (rows = table.css("tr")).empty?
    headers_count = rows[0].css("td, th").size
    return if rows[1..-1].any? { |row| row.css("td").size != headers_count }
    rows
  end

  def visit_tr(node)
    text = traverse(node)
    @within_html_block ? "<tr>\n#{text}</tr>\n" : text
  end

  TABLE_CELLS = %w[th td]
  def visit_table_cell(node)
    text = traverse(node)
    if @within_html_block
      element = create_element(node.name, "\n\n#{text}\n\n")
      node.attribute_nodes.each do |a|
        element[a.name] = a.value if %w[rowspan colspan].include?(a.name)
      end
      "#{element.to_html}\n"
    else
      text
    end
  end

  LISTS = %w[ul ol]
  def visit_list(node)
    prefix = block?(node.previous_element) ? "" : "\n"
    nested = node.ancestors("ul, ol, li").present?
    suffix = nested && node.next_element.nil? ? "" : "\n"
    "#{prefix}#{traverse(node)}#{suffix}"
  end

  def visit_li(node)
    text = traverse(node)

    lists = node.ancestors("ul, ol")
    marker = "ol" == lists[0]&.name ? "1. " : "- "
    indent = " " * marker.size
    suffix = node == node.parent.elements[-1] ? "" : "\n"

    text.gsub!(/\n{2,}/, "\n\n")
    text.gsub!(/^(?!\s*$)/) { indent }
    text.lstrip!

    "#{marker}#{text}#{suffix}"
  end

  EMPHASES = %w[i em]
  def visit_emphasis(node)
    text = traverse(node)

    return "" if text.empty?
    return " " if text.blank?
    return "<#{node.name}>#{text}</#{node.name}>" if text["\n"] || (text["*"] && text["_"])

    prefix = text[0][" "]
    suffix = text[-1][" "] if text.size > 1
    wrap = text["*"] ? "_" : "*"

    "#{prefix}#{wrap}#{text.strip}#{wrap}#{suffix}"
  end

  STRONGS = %w[b strong]
  def visit_strong(node)
    text = traverse(node)

    return "" if text.empty?
    return " " if text.blank?
    return "<#{node.name}>#{text}</#{node.name}>" if text["\n"] || (text["*"] && text["_"])

    prefix = text[0][" "]
    suffix = text[-1][" "] if text.size > 1
    wrap = text["*"] ? "__" : "**"

    "#{prefix}#{wrap}#{text.strip}#{wrap}#{suffix}"
  end

  STRIKES = %w[s strike]
  def visit_strike(node)
    text = traverse(node)

    return "" if text.empty?
    return " " if text.blank?
    return "<#{node.name}>#{text}</#{node.name}>" if text["\n"] || text["~~"]

    prefix = text[0][" "]
    suffix = text[-1][" "] if text.size > 1

    "#{prefix}~~#{text.strip}~~#{suffix}"
  end

  def visit_text(node)
    if @within_html_block
      node.to_html
    else
      node.text
    end
  end

  HTML5_BLOCK_ELEMENTS = %w[
    article
    aside
    details
    dialog
    figcaption
    figure
    footer
    header
    main
    nav
    section
  ]
  HEADINGS = %w[h1 h2 h3 h4 h5 h6]
  VISITORS =
    {
      "a" => ->(node) { visit_a(node) },
      "img" => ->(node) { visit_img(node) },
      "blockquote" => ->(node) { visit_blockquote(node) },
      "p" => ->(node) { visit_p(node) },
      "tt" => ->(node) { visit_tt(node) },
      "code" => ->(node) { visit_code(node) },
      "pre" => ->(node) { visit_pre(node) },
      "br" => ->(node) { visit_br(node) },
      "hr" => ->(node) { visit_hr(node) },
      "abbr" => ->(node) { visit_abbr(node) },
      "acronym" => ->(node) { visit_acronym(node) },
      "table" => ->(node) { visit_table(node) },
      "tr" => ->(node) { visit_tr(node) },
      "li" => ->(node) { visit_li(node) },
      "text" => ->(node) { visit_text(node) },
      "div" => ->(node) { visit_div(node) },
      ALLOWED => ->(node) { visit_html(node) },
      TABLE_CELLS => ->(node) { visit_table_cell(node) },
      LISTS => ->(node) { visit_list(node) },
      EMPHASES => ->(node) { visit_emphasis(node) },
      STRONGS => ->(node) { visit_strong(node) },
      STRIKES => ->(node) { visit_strike(node) },
      TRAVERSABLES => ->(node) { traverse(node) },
      HEADINGS => ->(node) { "#{"#" * node.name.last.to_i} #{traverse(node)}" },
    }.each_with_object({}) do |(tags, visitor), visitors|
        Array(tags).each { |tag| visitors[tag] = visitor }
      end
      .freeze

  def visit(node)
    visitor = VISITORS[node.name]
    instance_exec(node, &visitor) if visitor
  end

  def block?(node)
    return false if !node
    node.description&.block? || HTML5_BLOCK_ELEMENTS.include?(node.name)
  end

  def fragment_document
    @fragment_document ||= Nokogiri::HTML5::DocumentFragment.parse("").document
  end

  def create_element(tag, inner_html = nil, attributes = {})
    element = fragment_document.create_element(tag, nil, attributes)
    element.inner_html = inner_html if inner_html
    element
  end
end
