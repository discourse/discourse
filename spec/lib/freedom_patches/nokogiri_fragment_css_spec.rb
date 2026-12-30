# frozen_string_literal: true

RSpec.describe NokogiriFragmentCss do
  html = <<~HTML
    text<!-- comment -->
    <h1>one</h1><p class="a">top <a href="/x">1</a></p><p id="b">top <b><a>2</a></b></p>
    <div class="a c"><h1>two</h1><p>in <a class="a" href="https://example.com/?a=1,2">3</a></p><p>last</p>
      <div data-x="1"><p class="a"><img src="x.png"></p></div></div>
    <p>after</p><svg><a>4</a><script>5</script></svg><script>6</script><a class="a">7</a>
  HTML

  xml = <<~XML
    <p class="a"><a href="/x">1</a></p><x:p xmlns:x="urn:x"><x:a>2</x:a><a>3</a></x:p><a class="a"/>
  XML

  selectors = [
    "a",
    "*",
    "script",
    ".a",
    "#b",
    "p.a",
    "a[href]",
    'a[href*="a=1,2"]',
    "[data-x='1']",
    "div p",
    "div > p",
    "div div > p a",
    "a, p, .a",
    "img[src], source[src], div[data-x]",
    "a/@href",
    "h1 + p",
    "> p",
    "> a, p",
    "+ p",
    "~ p",
    "p:first",
    "p:first-child",
    "p:last-child",
    "p:first-of-type",
    "p:last-of-type",
    "p:nth-of-type(2)",
    "p:only-child",
    "p:not(.a)",
    "p:has(a)",
  ]

  fragments = {
    "HTML5" => -> { Nokogiri::HTML5.fragment(html) },
    "HTML4" => -> { Nokogiri::HTML4.fragment(html) },
    "XML" => -> { Nokogiri::XML.fragment(xml) },
    "XML with a default namespace" => -> { Nokogiri.XML('<root xmlns="urn:root"/>').fragment(xml) },
    "Loofah HTML5" => -> { Loofah.html5_fragment(html) },
    "Loofah HTML4" => -> { Loofah.html4_fragment(html) },
    "empty HTML5" => -> { Nokogiri::HTML5.fragment("") },
  }

  def unpatched(fragment, name, *args)
    Nokogiri::XML::DocumentFragment
      .instance_method(name)
      .super_method
      .bind_call(fragment, *args)
      .to_a
  end

  it "finds the same nodes in the same order as Nokogiri" do
    fragments.each do |name, build|
      fragment = build.call

      selectors.each do |selector|
        %i[css search].each do |method|
          expect(fragment.public_send(method, selector).to_a).to eq(
            unpatched(fragment, method, selector),
          ),
          "#{method} #{selector} in #{name}"
        end
      end
    end
  end

  it "finds the same nodes for siblings and several selectors, in the order an element would" do
    fragment = Nokogiri::HTML5.fragment(html)
    wrapper = Nokogiri::HTML5.fragment("<section>#{html}</section>").children.first

    [["h1 ~ p"], %w[p a]].each do |args|
      found = fragment.css(*args)

      expect(found).to match_array(unpatched(fragment, :css, *args))
      expect(found.map(&:to_html)).to eq(wrapper.css(*args).map(&:to_html))
    end
  end

  it "accepts namespaces" do
    fragment = Nokogiri::XML.fragment(xml)

    expect(fragment.css("x|a", "x" => "urn:x").map(&:text)).to eq(["2"])
  end

  it "is still needed" do
    fragment = Nokogiri::HTML5.fragment("<p></p><b></b><p></p>")

    expect(unpatched(fragment, :css, "p", "b").map(&:name)).to eq(%w[p b p]),
    "Nokogiri now searches a fragment with one query. Delete lib/freedom_patches/nokogiri_fragment_css.rb."
  end
end
