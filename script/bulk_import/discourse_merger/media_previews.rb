# frozen_string_literal: true

require "tempfile"

module BulkImport::DiscourseMerge
  # rubyXL retains drawing parts on read but doesn't author pictures. Add one
  # spreadsheet drawing containing only locally rendered raster thumbnails.
  module MediaPreviews
    REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    PACKAGE = "http://schemas.openxmlformats.org/package/2006/relationships"
    XDR = "http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"
    DRAWING = "http://schemas.openxmlformats.org/drawingml/2006/main"

    def self.thumbnail(file)
      coder =
        {
          ".png" => "png",
          ".jpeg" => "jpeg",
          ".jpg" => "jpeg",
          ".gif" => "gif",
          ".webp" => "webp",
        }[
          file.extname.downcase
        ]
      return unless coder && file.file?
      Tempfile.create(%w[merge-preview .jpg]) do |preview|
        success =
          system(
            "magick",
            "-limit",
            "memory",
            "64MiB",
            "-limit",
            "time",
            "10",
            "#{coder}:#{file}[0]",
            "-auto-orient",
            "-thumbnail",
            "192x110>",
            "-background",
            "white",
            "-alpha",
            "remove",
            "-gravity",
            "center",
            "-extent",
            "192x110",
            "-strip",
            "-quality",
            "78",
            "jpeg:#{preview.path}",
            out: File::NULL,
            err: File::NULL,
          )
        File.binread(preview.path) if success
      end
    rescue Errno::ENOENT
      nil
    end

    def self.embed(bytes, rows, configuration)
      images, anchors = {}, []
      total = 0
      rows.each_with_index do |row, index|
        _, side, _, _, _, _, key, digest = row
        next if digest.empty?
        unless images.key?(digest)
          file =
            Artifacts.upload_path(
              configuration.data.fetch("#{side}_upload_root"),
              key,
              existing: false,
            )
          if total < 24.megabytes && file.file? && Digest::SHA256.file(file).hexdigest == digest
            images[digest] = thumbnail(file)
            total += images[digest].to_s.bytesize
          end
        end
        anchors << [index + 1, digest] if images[digest]
      end
      return bytes if anchors.empty?
      parts = {}
      Zip::File.open_buffer(bytes) do |zip|
        zip.each { |entry| parts[entry.name] = entry.get_input_stream.read }
      end
      sheet = Nokogiri.XML(parts.fetch("xl/worksheets/sheet1.xml"))
      sheet.root.add_child(%(<drawing xmlns:r="#{REL}" r:id="rIdPreview"/>))
      sheet_rows = sheet.xpath("//*[local-name()='row']").index_by { |node| node["r"].to_i }
      anchors.each do |row, _|
        node = sheet_rows.fetch(row + 1)
        node["ht"] = "85"
        node["customHeight"] = "1"
      end
      parts["xl/worksheets/sheet1.xml"] = sheet.to_xml
      rel_path = "xl/worksheets/_rels/sheet1.xml.rels"
      sheet_rels = Nokogiri.XML(parts.fetch(rel_path) { %(<Relationships xmlns="#{PACKAGE}"/>) })
      sheet_rels.root.add_child(
        %(<Relationship Id="rIdPreview" Type="#{REL}/drawing" Target="../drawings/media.xml"/>),
      )
      parts[rel_path] = sheet_rels.to_xml
      ids = {}
      relations =
        images.filter_map do |digest, jpeg|
          next unless jpeg
          id = ids[digest] = ids.size + 1
          parts["xl/media/review#{id}.jpg"] = jpeg
          %(<Relationship Id="rId#{id}" Type="#{REL}/image" Target="../media/review#{id}.jpg"/>)
        end
      parts[
        "xl/drawings/_rels/media.xml.rels"
      ] = %(<Relationships xmlns="#{PACKAGE}">#{relations.join}</Relationships>)
      pictures = anchors.map { |row, digest| <<~XML }
          <xdr:oneCellAnchor><xdr:from><xdr:col>8</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>#{row}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
          <xdr:ext cx="1828800" cy="1047750"/><xdr:pic><xdr:nvPicPr><xdr:cNvPr id="#{row}" name="Preview #{row}"/><xdr:cNvPicPr/></xdr:nvPicPr>
          <xdr:blipFill><a:blip r:embed="rId#{ids.fetch(digest)}"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>
          <xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor>
        XML
      parts[
        "xl/drawings/media.xml"
      ] = %(<xdr:wsDr xmlns:xdr="#{XDR}" xmlns:a="#{DRAWING}" xmlns:r="#{REL}">#{pictures.join}</xdr:wsDr>)
      types = Nokogiri.XML(parts.fetch("[Content_Types].xml"))
      unless types.at_xpath("//*[@Extension='jpg']")
        types.root.add_child('<Default Extension="jpg" ContentType="image/jpeg"/>')
      end
      types.root.add_child(
        '<Override PartName="/xl/drawings/media.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>',
      )
      parts["[Content_Types].xml"] = types.to_xml
      Zip::OutputStream
        .write_buffer do |zip|
          parts.each do |name, contents|
            zip.put_next_entry(name)
            zip.write(contents)
          end
        end
        .string
    end
  end
end
