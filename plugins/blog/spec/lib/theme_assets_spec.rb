# frozen_string_literal: true

RSpec.describe Blog::ThemeAssets do
  fab!(:admin)

  describe ".valid_path?" do
    it "accepts fonts and images in up to three folders" do
      expect(
        %w[logo.svg fonts/Kaio-Black.woff a/b/c/photo_1.JPG].all? do
          described_class.valid_path?(it)
        end,
      ).to eq(true)
    end

    it "rejects other file types, deep or hidden folders, and paths that leave the folder" do
      expect(
        %w[
          theme.js
          notes
          a/b/c/d/logo.png
          ../logo.png
          /logo.png
          .hidden/logo.png
          my\ logo.png
        ].none? { described_class.valid_path?(it) },
      ).to eq(true)
      expect(described_class.valid_path?("#{"a" * 200}.png")).to eq(false)
    end
  end

  describe ".store" do
    subject(:assets) { described_class.store(files, user: admin) }

    let(:files) { { "fonts/body.woff2" => "font bytes".b, "logo.png" => "image bytes".b } }

    it "keeps each file as a public upload, byte for byte" do
      expect(assets.keys).to eq(%w[fonts/body.woff2 logo.png])

      uploads = Upload.where(id: assets.values).index_by(&:id)
      expect(uploads.values).to all(have_attributes(secure: false))
      expect(uploads[assets["fonts/body.woff2"]]).to have_attributes(
        original_filename: "body.woff2",
        filesize: 10,
      )
      expect(described_class.read("assets" => assets)).to eq(files)
    end

    context "with an SVG file" do
      let(:files) { { "logo.svg" => <<~SVG.b } }
          <?xml version="1.0"?>
          <!DOCTYPE svg [<!ENTITY secret SYSTEM "file:///etc/passwd">]>
          <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" onload="alert(1)">
            <script>alert(2)</script>
            <foreignObject><iframe src="https://example.com"></iframe></foreignObject>
            <a href="javascript:alert(3)"><circle r="1"/></a>
            <linearGradient id="fade"><stop offset="0"/></linearGradient>
            <linearGradient id="copy" xlink:href="#fade"/>
            <use href="https://example.com/sprite.svg#icon"/>
            <path d="M0 0h1" fill="url(#fade)" onclick="alert(4)"/>
            <text>&secret;</text>
          </svg>
        SVG

      let(:stored) { described_class.read("assets" => assets)["logo.svg"] }

      it "keeps the drawing and strips scripts, event handlers and outside references" do
        svg = Nokogiri.XML(stored)

        expect(svg.root.name).to eq("svg")
        expect(svg.internal_subset).to be_nil
        expect(svg.xpath("//*").map(&:name).uniq).to contain_exactly(
          "svg",
          "linearGradient",
          "stop",
          "use",
          "path",
          "text",
        )
        expect(svg.xpath("//@*").map(&:name)).to contain_exactly(
          "id",
          "offset",
          "id",
          "href",
          "d",
          "fill",
        )
        expect(svg.xpath("//@*[local-name()='href']").map(&:value)).to eq(["#fade"])
        expect(stored).not_to include("alert", "example.com", "secret")
      end

      it "refuses a file that isn't an SVG drawing" do
        files["logo.svg"] = "<html><script>alert(1)</script></html>".b

        expect { assets }.to raise_error(
          Blog::ThemeImporter::InvalidTheme,
          I18n.t("blog.themes.asset_invalid", file: "logo.svg"),
        )
      end
    end

    it "refuses a file the site doesn't allow in themes" do
      SiteSetting.theme_authorized_extensions = "png"

      expect { assets }.to raise_error(
        Blog::ThemeImporter::InvalidTheme,
        %r{\Afonts/body\.woff2 couldn't be stored: },
      )
    end
  end

  describe ".rewrite_css" do
    subject(:css) { described_class.rewrite_css(source, theme) }

    fab!(:font) { Fabricate(:upload, url: "/uploads/default/original/1X/font.woff2") }

    let(:theme) { { "assets" => { "fonts/body.woff2" => font.id } } }
    let(:url) { "http://test.localhost/uploads/default/original/1X/font.woff2" }
    let(:source) { <<~CSS }
        @font-face { src: url("assets/fonts/body.woff2"); }
        .a { background: url(assets/fonts/body.woff2); }
        .b { background: url( './assets/fonts/body.woff2' ); }
        .c { background: url("assets/missing.png"); }
        .d { background: url("https://example.com/assets/fonts/body.woff2"); }
      CSS

    it "points references to the theme's files at their uploads and leaves the rest alone" do
      expect(css).to eq(<<~CSS)
        @font-face { src: url("#{url}"); }
        .a { background: url("#{url}"); }
        .b { background: url("#{url}"); }
        .c { background: url("assets/missing.png"); }
        .d { background: url("https://example.com/assets/fonts/body.woff2"); }
      CSS
    end

    it "serves the files from the CDN when there is one" do
      set_cdn_url("https://cdn.example.com")

      expect(css).to include(
        'url("https://cdn.example.com/uploads/default/original/1X/font.woff2")',
      )
    end

    it "returns the stylesheet untouched for a theme without files" do
      expect(described_class.rewrite_css(source, {})).to eq(source)
    end
  end

  describe ".urls" do
    fab!(:upload)

    it "skips a file whose upload is gone" do
      theme = { "assets" => { "logo.png" => upload.id, "gone.png" => 0 } }

      expect(described_class.urls(theme)).to eq("logo.png" => UrlHelper.absolute(upload.url))
    end
  end
end
