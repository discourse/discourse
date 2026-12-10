# frozen_string_literal: true

module Email
  module HtmlPreview
    # Bound the extra HTML bytes produced by multiple references to the same MIME part.
    MAX_REPEATED_IMAGE_BYTES = 16.megabytes

    def self.render(html, mail)
      begin
        document = Nokogiri::HTML5.parse(html)
      rescue ArgumentError
        # Preserve the sender's HTML when it exceeds the HTML parser's limits.
        return html
      end

      # Browsers can skip a scrollable frame if its document has no keyboard stops.
      body = document.at_css("body")
      body["tabindex"] = "0" if body
      resolve_inline_images(document, mail) if mail.multipart? && html.match?(/cid:/i)
      document.to_html
    end

    def self.resolve_inline_images(document, mail)
      references =
        document
          .xpath("//img/@src | //@background")
          .group_by do |attribute|
            if id = attribute.value.strip[/\Acid:(.+)\z/i, 1]
              URI::DEFAULT_PARSER.unescape(id)
            end
          end
      references.delete(nil)
      return if references.empty?

      styles = []
      repeat_budget = MAX_REPEATED_IMAGE_BYTES
      mail.all_parts.each do |part|
        next unless part.content_id && part.mime_type&.match?(%r{\Aimage/[a-z0-9.+-]+\z}i)
        attributes = references.delete(part.content_id.delete_prefix("<").delete_suffix(">"))
        next unless attributes

        url = "data:#{part.mime_type};base64,#{Base64.strict_encode64(part.body.decoded)}"
        attributes.shift.value = url
        repeat_bytes = url.bytesize * attributes.size
        if repeat_bytes <= repeat_budget
          repeat_budget -= repeat_bytes
          attributes.each { |attribute| attribute.value = url }
        else
          # Share a CSS image across the remaining copies so each one still prints.
          variable = "--discourse-email-image-#{styles.length}"
          styles << "#{variable}:url(#{url})"
          attributes.each do |attribute|
            element = attribute.parent
            property = attribute.name == "src" ? "content" : "background-image"
            element["style"] = "#{element["style"]};#{property}:var(#{variable})"
            attribute.remove
          end
        end
      end

      if styles.present?
        style = document.create_element("style", ":root{#{styles.join(";")}}")
        document.at_css("head").add_child(style)
      end
    end
    private_class_method :resolve_inline_images
  end
end
