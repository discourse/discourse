# frozen_string_literal: true

# Backport of https://github.com/sparklemotion/nokogiri/pull/3843. Delete it when Nokogiri has the change.
module NokogiriFragmentCss
  CONTEXTS = %w[.// node()/self::].freeze

  def css(*args)
    child ? Nokogiri::XML::Searchable.instance_method(:css).bind_call(self, *args) : super
  end

  def search(*args)
    child ? Nokogiri::XML::Searchable.instance_method(:search).bind_call(self, *args) : super
  end

  private

  def xpath_query_from_css_rule(rule, ns)
    xpaths =
      CONTEXTS.flat_map do |prefix|
        visitor =
          Nokogiri::CSS::XPathVisitor.new(
            builtins: Nokogiri::CSS::XPathVisitor::BuiltinsConfig::OPTIMAL,
            doctype: document.xpath_doctype,
            prefix:,
            namespaces: ns,
          )
        Nokogiri::CSS.xpath_for(rule.to_s, visitor:)
      end

    # A selector that starts with a combinator, like "> p", is relative to each top-level node.
    xpaths.map { |xpath| xpath.sub(%r{\A\./(?!/)}, "node()/") }.join(" | ")
  end
end

Nokogiri::XML::DocumentFragment.prepend(NokogiriFragmentCss)
