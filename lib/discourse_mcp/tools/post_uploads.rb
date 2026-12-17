# frozen_string_literal: true

require "base64"

module DiscourseMcp
  module Tools
    module PostUploads
      MAX_IMAGE_DIMENSION = 1568
      INLINE_IMAGE_EXTENSIONS = %w[jpg jpeg png gif webp].freeze
      RESPONSE_HEADROOM_BYTES = 64.kilobytes

      UPLOAD_SCHEMA =
        SchemaDefinition.object(
          short_url: SchemaDefinition.string,
          url: SchemaDefinition.string,
          original_filename: SchemaDefinition.string,
          extension: SchemaDefinition.string(nullable: true),
          mime_type: SchemaDefinition.string,
          kind: SchemaDefinition.string(enum: %w[image video audio file]),
          filesize: SchemaDefinition.integer,
          width: SchemaDefinition.integer(nullable: true),
          height: SchemaDefinition.integer(nullable: true),
          secure: SchemaDefinition::BOOLEAN,
        )

      module_function

      def for_post(post)
        Upload
          .joins(:upload_references)
          .where(upload_references: { target_type: "Post", target_id: post.id })
          .order(:id)
          .distinct
      end

      # Matches UploadsController#lookup_urls: uploads bound to a post the user
      # cannot see are left out, as are uploads bound to a private message when
      # the token lacks the private message scope.
      def visible(uploads, request_context)
        uploads
          .includes(access_control_post: :topic)
          .select do |upload|
            next true if upload.access_control_post_id.blank?
            next false if !request_context.guardian.can_see_upload?(upload)

            !upload.access_control_post&.topic&.private_message? ||
              request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ)
          end
      end

      def as_json(upload)
        {
          short_url: upload.short_url,
          url: absolute_url(upload.url, secure: secure?(upload)),
          original_filename: upload.original_filename,
          extension: upload.extension,
          mime_type: mime_type(upload),
          kind: kind(upload),
          filesize: upload.filesize,
          width: upload.width,
          height: upload.height,
          secure: secure?(upload),
        }
      end

      def kind(upload)
        extension = upload.extension.to_s.downcase
        if FileHelper.supported_images.include?(extension)
          "image"
        elsif FileHelper.supported_video.include?(extension)
          "video"
        elsif FileHelper.supported_audio.include?(extension)
          "audio"
        else
          "file"
        end
      end

      def mime_type(upload)
        extension = upload.extension.presence || File.extname(upload.original_filename.to_s)
        Rack::Mime.mime_type(".#{extension.to_s.delete_prefix(".").downcase}")
      end

      def secure?(upload)
        SiteSetting.secure_uploads? && upload.secure?
      end

      def absolute_url(url, secure: false)
        url = secure ? UrlHelper.cook_url(url, secure: true) : Discourse.store.cdn_url(url)
        url = "#{Discourse.base_protocol}:#{url}" if url.start_with?("//")
        UrlHelper.absolute(url)
      end
    end

    class ReadPostUpload
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[post_id upload],
          post_id: SchemaDefinition.integer(minimum: 1),
          upload: SchemaDefinition.string(min_length: 1, max_length: 255),
        )
      # Results carry image content. MCP requires structuredContent whenever an
      # output schema is declared, and clients such as Codex then drop the image.
      OUTPUT_SCHEMA = nil
      READS_PER_MINUTE = 30

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        post = ToolHelpers.visible_post!(arguments.fetch("post_id"), request_context)
        upload = find_upload(post, arguments.fetch("upload"), request_context)

        if PostUploads.secure?(upload)
          raise ToolError, I18n.t("mcp.errors.secure_upload_not_supported")
        end

        RateLimiter.new(user, "mcp-upload-reads", READS_PER_MINUTE, 1.minute).performed!

        metadata = PostUploads.as_json(upload)
        content = []
        notes = []

        image_source =
          case metadata[:kind]
          when "image"
            upload
          when "video"
            video_thumbnail(post, upload, request_context)
          end

        if image_source
          image, width, height = image_content(image_source)
          if image
            content << image
            notes << "video thumbnail" if metadata[:kind] == "video"
            if image_source == upload && width != upload.width
              notes << "image resized to #{width}x#{height}"
            end
          else
            notes << "image not included (too large or unsupported format); use the link"
          end
        end

        if metadata[:kind] != "image" && SiteSetting.prevent_anons_from_downloading_files
          notes << "downloading this file requires a logged-in user"
        end

        content.unshift({ type: "text", text: JSON.generate(metadata.merge(notes:)) })
        content << {
          type: "resource_link",
          uri: metadata[:url],
          name: metadata[:original_filename],
          mimeType: metadata[:mime_type],
          size: metadata[:filesize],
        }

        { content:, isError: false }
      end

      def self.find_upload(post, reference, request_context)
        sha1 = Upload.sha1_from_short_url(reference) || Upload.sha1_from_short_path(reference)
        upload =
          sha1 &&
            PostUploads.visible(PostUploads.for_post(post).where(sha1:), request_context).first
        upload or raise ToolError, I18n.t("mcp.errors.upload_not_found")
      end
      private_class_method :find_upload

      # Video thumbnails are named after the video's sha1 and referenced by the same post.
      def self.video_thumbnail(post, upload, request_context)
        thumbnails =
          PostUploads
            .for_post(post)
            .where("original_filename LIKE ?", "#{Upload.sanitize_sql_like(upload.sha1)}.%")
            .reorder(id: :desc)
        thumbnail = PostUploads.visible(thumbnails, request_context).first
        thumbnail if thumbnail && !PostUploads.secure?(thumbnail)
      end
      private_class_method :video_thumbnail

      def self.image_content(upload)
        return if PostUploads::INLINE_IMAGE_EXTENSIONS.exclude?(upload.extension.to_s.downcase)

        source, width, height = sized_image(upload)
        return if source.blank? || source.filesize.to_i > max_image_bytes

        # Despite its name, BaseStore#download compares max_file_size_kb against bytes.
        file = Discourse.store.download(source, max_file_size_kb: max_image_bytes)
        return if file.blank?

        data = File.binread(file.respond_to?(:path) ? file.path : file)
        return if data.bytesize > max_image_bytes

        image = {
          type: "image",
          data: Base64.strict_encode64(data),
          mimeType: Rack::Mime.mime_type(".#{source.extension.delete_prefix(".").downcase}"),
        }
        [image, width, height]
      ensure
        file.close if file.respond_to?(:close)
      end
      private_class_method :image_content

      def self.sized_image(upload)
        width = upload.width.to_i
        height = upload.height.to_i
        max = PostUploads::MAX_IMAGE_DIMENSION

        if width.zero? || height.zero? || (width <= max && height <= max)
          return upload, width, height
        end

        target_width, target_height =
          ImageSizer.resize(width, height, max_width: max, max_height: max)
        optimized = upload.get_optimized_image(target_width, target_height)
        return if optimized.blank?

        [optimized, optimized.width, optimized.height]
      end
      private_class_method :sized_image

      def self.max_image_bytes
        ((SiteSetting.mcp_max_response_bytes - PostUploads::RESPONSE_HEADROOM_BYTES) * 3) / 4
      end
      private_class_method :max_image_bytes
    end
  end
end
