# frozen_string_literal: true

require "base64"
require "tempfile"

require "fastimage"

class UploadCreator
  REQUESTER_UPLOAD_TYPES = %w[avatar profile_background card_background composer].freeze

  class RequesterUploadError < StandardError
    attr_reader :code

    def initialize(code = nil, message: nil)
      @code = code
      super(message)
    end
  end

  def self.create_for_requester!(guardian:, type:, image_data: nil, url: nil, filename: nil)
    user = guardian.user or raise Discourse::InvalidAccess
    raise RequesterUploadError.new(:invalid_upload_type) if REQUESTER_UPLOAD_TYPES.exclude?(type)
    validate_requester_upload_source!(image_data:, url:, filename:)
    if type == "avatar" &&
         (
           SiteSetting.discourse_connect_overrides_avatar || SiteSetting.auth_overrides_avatar ||
             !user.in_any_groups?(SiteSetting.uploaded_avatars_allowed_groups_map)
         )
      raise Discourse::InvalidAccess
    end

    RateLimiter.new(
      user,
      "uploads-per-minute",
      SiteSetting.max_uploads_per_minute,
      1.minute,
    ).performed!
    file = requester_uploaded_file(image_data, filename) if image_data.present?
    upload =
      create_from_source(
        current_user: user,
        file:,
        url:,
        type:,
        for_private_message: false,
        for_site_setting: false,
        pasted: false,
        is_api: true,
        retain_hours: 0,
      )
    unless upload.is_a?(Upload)
      raise RequesterUploadError.new(message: Array(upload[:errors] || upload["errors"]).join(", "))
    end
    upload
  end

  def self.validate_requester_upload_source!(image_data:, url:, filename:)
    sources = [image_data.present?, url.present?].count(true)
    if sources != 1 || (image_data.present? && filename.blank?)
      raise RequesterUploadError.new(:invalid_upload_source)
    end
    return if url.blank?

    uri = URI.parse(url)
    unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank?
      raise RequesterUploadError.new(:invalid_upload_url)
    end
  rescue URI::InvalidURIError
    raise RequesterUploadError.new(:invalid_upload_url)
  end
  private_class_method :validate_requester_upload_source!

  def self.requester_uploaded_file(encoded, filename)
    maximum_size = [SiteSetting.max_image_size_kb, SiteSetting.max_attachment_size_kb].max.kilobytes
    if encoded.bytesize > ((maximum_size * 4) / 3) + 4
      raise RequesterUploadError.new(:upload_too_large)
    end
    decoded = Base64.strict_decode64(encoded)
    raise RequesterUploadError.new(:upload_too_large) if decoded.bytesize > maximum_size

    tempfile = Tempfile.new("discourse-requester-upload")
    tempfile.binmode
    tempfile.write(decoded)
    tempfile.rewind
    ActionDispatch::Http::UploadedFile.new(tempfile:, filename:)
  rescue ArgumentError
    tempfile&.close!
    raise RequesterUploadError.new(:invalid_upload_data)
  end
  private_class_method :requester_uploaded_file

  def self.create_from_source(
    current_user:,
    file:,
    url:,
    type:,
    for_private_message:,
    for_site_setting:,
    site_setting_name: nil,
    pasted:,
    is_api:,
    retain_hours:
  )
    if file.nil?
      if url.present? && is_api
        maximum_upload_size = [
          SiteSetting.max_image_size_kb,
          max_attachment_size_for_user(current_user),
        ].max.kilobytes
        tempfile =
          begin
            FileHelper.download(
              url,
              follow_redirect: true,
              max_file_size: maximum_upload_size,
              tmp_file_name: "discourse-upload-#{type}",
            )
          rescue StandardError
            nil
          end
        filename = File.basename(URI.parse(url).path)
      end
    else
      tempfile = file.tempfile
      filename = file.original_filename
    end

    return { errors: [I18n.t("upload.file_missing")] } if tempfile.nil?

    opts = { type:, for_private_message:, for_site_setting:, site_setting_name:, pasted: }

    upload = UploadCreator.new(tempfile, filename, opts).create_for(current_user.id)

    if upload.errors.empty? && current_user.admin?
      upload.update_columns(retain_hours: retain_hours) if retain_hours > 0
    end

    upload.errors.empty? ? upload : { errors: upload.errors.to_hash.values.flatten }
  ensure
    tempfile&.close!
  end

  def self.max_attachment_size_for_user(user)
    if user.id == Discourse::SYSTEM_USER_ID && !SiteSetting.system_user_max_attachment_size_kb.zero?
      SiteSetting.system_user_max_attachment_size_kb
    else
      SiteSetting.max_attachment_size_kb
    end
  end

  TYPES_TO_CROP = %w[avatar card_background custom_emoji profile_background].each(&:freeze)

  ADMIN_ASSET_TYPES = %w[
    badge_image
    branding
    custom_emoji
    category_background
    category_background_dark
    category_logo
    category_logo_dark
    group_flair
  ].each(&:freeze)

  ALLOWED_SVG_ELEMENTS = %w[
    circle
    clipPath
    defs
    ellipse
    feGaussianBlur
    filter
    g
    line
    linearGradient
    marker
    path
    polygon
    polyline
    radialGradient
    rect
    stop
    style
    svg
    text
    textPath
    tref
    tspan
    use
  ].each(&:freeze)

  # Available options
  #  - type (string)
  #  - origin (string)
  #  - for_group_message (boolean)
  #  - for_theme (boolean)
  #  - for_private_message (boolean)
  #  - pasted (boolean)
  #  - for_export (boolean)
  #  - for_gravatar (boolean)
  #  - skip_validations (boolean)
  def initialize(file, filename, opts = {})
    @file = file
    @filename = (filename || "").gsub(/[^[:print:]]/, "")
    @upload = Upload.new(original_filename: @filename, filesize: 0)
    @opts = opts
    @filesize = @opts[:filesize] if @opts[:external_upload_too_big]
    @opts[:validate] = (
      if opts[:skip_validations].present?
        !ActiveRecord::Type::Boolean.new.cast(opts[:skip_validations])
      else
        true
      end
    )
  end

  def create_for(user_id)
    if filesize <= 0
      @upload.errors.add(:base, I18n.t("upload.empty"))
      return @upload
    end

    @image_info =
      begin
        image = FastImage.new(@file)
        image.type # eager load to rescue errors early
        image
      rescue StandardError
        nil
      end

    if @opts[:type] == "avatar" && @image_info&.type == :ico
      @upload.errors.add(:base, I18n.t("upload.ico_as_avatar"))
      return @upload
    end

    if @opts[:type] == "avatar" && !FileHelper.is_supported_image?("avatar.#{@image_info&.type}")
      @upload.errors.add(:base, I18n.t("upload.unsupported_avatar_format"))
      return @upload
    end

    is_image = FileHelper.is_supported_image?(@filename)
    is_image ||= @image_info && FileHelper.is_supported_image?("test.#{@image_info.type}")
    is_image = false if @opts[:for_theme]
    is_thumbnail = SiteSetting.video_thumbnails_enabled && @opts[:type] == "thumbnail"

    # If this is present then it means we are creating an upload record from
    # an external_upload_stub and the file is > ExternalUploadManager::DOWNLOAD_LIMIT,
    # so we have not downloaded it to a tempfile. no modifications can be made to the
    # file in this case because it does not exist; we simply move it to its new location
    # in S3
    #
    # FIXME: I've added a bunch of external_upload_too_big checks littered
    # throughout the UploadCreator code. It would be better to have two separate
    # classes with shared methods, rather than doing all these checks all over the
    # place. Needs a refactor.
    external_upload_too_big = @opts[:external_upload_too_big]

    DistributedMutex.synchronize("upload_#{user_id}_#{@filename}") do
      if is_image && !external_upload_too_big
        extract_image_info!
        return @upload if @upload.errors.present?

        if @image_info.type == :svg
          clean_svg!
        elsif @image_info.type != :ico && (!Rails.env.test? || @opts[:force_optimize])
          case @image_info.type
          when :png
            convert_png_to_jpeg! if convert_png_to_jpeg?
          end
          fix_orientation! if should_fix_orientation?
          crop! if should_crop?
          optimize! if should_optimize?
          downsize! if should_downsize?
          return @upload if is_still_too_big?
        end

        # conversion may have switched the type
        image_type = @image_info.type.to_s
      end

      # compute the sha of the file and generate a unique hash
      # which is only used for secure uploads
      sha1 = Upload.generate_digest(@file) if !external_upload_too_big
      unique_hash = generate_fake_sha1_hash if SiteSetting.secure_uploads ||
        external_upload_too_big || is_thumbnail

      # we do not check for duplicate uploads if secure uploads is
      # enabled because we use a unique access hash to differentiate
      # between uploads instead of the sha1, and to get around various
      # access/permission issues for uploads
      # We do not check for duplicate uploads for video thumbnails because
      # their filename needs to match with their corresponding video. This also
      # enables rebuilding the html on a topic to regenerate a thumbnail.
      if !SiteSetting.secure_uploads && !external_upload_too_big && !is_thumbnail
        # do we already have that upload?
        @upload = Upload.find_by(sha1: sha1)

        # make sure the previous upload has not failed
        if @upload && @upload.url.blank?
          @upload.destroy
          @upload = nil
        end

        # return the previous upload if any
        if @upload
          add_metadata!
          UserUpload.find_or_create_by!(user_id: user_id, upload_id: @upload.id) if user_id
          return @upload
        end
      end

      fixed_original_filename = nil

      if is_image && !external_upload_too_big
        current_extension = File.extname(@filename).downcase.sub("jpeg", "jpg")
        expected_extension = ".#{image_type}".downcase.sub("jpeg", "jpg")

        # we have to correct original filename here, no choice
        # otherwise validation will fail and we can not save
        # TODO decide if we only run the validation on the extension
        if current_extension != expected_extension
          basename = File.basename(@filename, current_extension).presence || "image"
          fixed_original_filename = "#{basename}#{expected_extension}"
        end
      end

      # create the upload otherwise
      @upload = Upload.new
      @upload.user_id = user_id
      @upload.original_filename = fixed_original_filename || @filename
      @upload.filesize = filesize
      @upload.sha1 =
        (
          if SiteSetting.secure_uploads? || external_upload_too_big || is_thumbnail
            unique_hash
          else
            sha1
          end
        )
      @upload.original_sha1 = SiteSetting.secure_uploads? ? sha1 : nil
      @upload.url = ""
      @upload.origin = @opts[:origin][0...2000] if @opts[:origin]
      @upload.extension = image_type || File.extname(@filename)[1..10]

      if is_image && !external_upload_too_big
        if @image_info.type.to_s == "svg"
          w, h = [0, 0]

          begin
            w, h =
              DiscourseVips.svg_dimensions(
                input_path: @file.path,
                timeout: Upload::MAX_IDENTIFY_SECONDS,
              )
          rescue StandardError
            # use default 0, 0
          end
        else
          w, h = @image_dimensions
        end

        @upload.thumbnail_width, @upload.thumbnail_height = ImageSizer.resize(w, h)
        @upload.width, @upload.height = w, h
        @upload.animated = animated?
        @upload.calculate_dominant_color!(@file.path)
      end

      add_metadata!

      if SiteSetting.secure_uploads
        secure, reason =
          UploadSecurity.new(@upload, @opts.merge(creating: true)).should_be_secure_with_reason
        attrs = @upload.secure_params(secure, reason, "upload creator")
        @upload.assign_attributes(attrs)
      end

      # Callbacks using this event to validate the upload or the file must add errors to the
      # upload errors object.
      #
      # Can't do any validation of the file if external_upload_too_big because we don't have
      # the actual file.
      if !external_upload_too_big
        DiscourseEvent.trigger(:before_upload_creation, @file, is_image, @upload, @opts[:validate])
      end
      return @upload unless @upload.errors.empty? && @upload.save(validate: @opts[:validate])

      store = Discourse.store

      # Only move the already-uploaded external object into place when we never
      # downloaded it (it was too big to fetch to a local tempfile). Whenever the
      # validated local bytes are available we must store those instead: the
      # external object is mutable and could be swapped after validation, which
      # would decouple the stored content from the sha1 we record and use for
      # cross-user deduplication.
      should_move =
        @opts[:existing_external_upload_key].present? && store.external? && external_upload_too_big

      if should_move
        # move the file in the store instead of reuploading
        url =
          store.move_existing_stored_upload(
            existing_external_upload_key: @opts[:existing_external_upload_key],
            upload: @upload,
          )
      else
        # store the file and update its url
        File.open(@file.path) { |f| url = store.store_upload(f, @upload) }
        if @opts[:existing_external_upload_key]
          store.delete_file(@opts[:existing_external_upload_key])
        end
      end

      if url.present?
        @upload.url = url
        @upload.save!(validate: @opts[:validate])
      else
        @upload.errors.add(
          :url,
          I18n.t("upload.store_failure", upload_id: @upload.id, user_id: user_id),
        )
      end

      if @upload.errors.empty? && is_image && @opts[:type] == "avatar" && @upload.extension != "svg"
        Jobs.enqueue(:create_avatar_thumbnails, upload_id: @upload.id)
      end

      if @upload.errors.empty?
        UserUpload.find_or_create_by!(user_id: user_id, upload_id: @upload.id) if user_id
      end

      @upload
    end
  ensure
    if @file
      @file.respond_to?(:close!) ? @file.close! : @file.close
    end
  end

  def extract_image_info!
    @image_dimensions = nil
    @image_info =
      begin
        image = FastImage.new(@file)
        image.type # eager load to rescue errors early
        @image_dimensions =
          if image.type == :gif
            DiscourseVips.gif_dimensions(
              input_path: @file.path,
              timeout: Upload::MAX_IDENTIFY_SECONDS,
            )
          else
            image.size
          end
        image
      rescue StandardError
        nil
      end
    @file.rewind

    if @image_info.nil?
      @upload.errors.add(:base, I18n.t("upload.images.size_not_found"))
    elsif filesize <= 0
      @upload.errors.add(:base, I18n.t("upload.empty"))
    elsif pixels == 0 && @image_info.type.to_s != "svg"
      @upload.errors.add(:base, I18n.t("upload.images.size_not_found"))
    elsif max_image_pixels > 0 && pixels >= max_image_pixels
      @upload.errors.add(
        :base,
        I18n.t(
          "upload.images.larger_than_x_megapixels",
          max_image_megapixels: SiteSetting.max_image_megapixels,
          original_filename: @upload.original_filename,
        ),
      )
    end
  end

  MIN_PIXELS_TO_CONVERT_TO_JPEG = 1280 * 720

  MIN_CONVERT_TO_JPEG_BYTES_SAVED = 75_000
  MIN_CONVERT_TO_JPEG_SAVING_RATIO = 0.70

  MAX_CONVERT_FORMAT_SECONDS = 20
  def should_downsize?
    max_image_size > 0 && filesize >= max_image_size && !animated?
  end

  def downsize!
    3.times do
      original_size = filesize
      down_tempfile = Tempfile.new(["down", ".#{@image_info.type}"])

      from = @file.path
      to = down_tempfile.path

      OptimizedImage.ensure_safe_paths!(from, to)

      OptimizedImage.downsize(from: from, to: to, scale: 0.5, raise_on_error: true)

      @file.respond_to?(:close!) ? @file.close! : @file.close
      @file = down_tempfile

      extract_image_info!

      return if filesize >= original_size || pixels == 0 || !should_downsize?
    end
  rescue StandardError
    @upload.errors.add(:base, I18n.t("upload.optimize_failure_message"))
  end

  def is_still_too_big?
    if max_image_pixels > 0 && pixels >= max_image_pixels
      @upload.errors.add(
        :base,
        I18n.t(
          "upload.images.larger_than_x_megapixels",
          max_image_megapixels: SiteSetting.max_image_megapixels,
          original_filename: @upload.original_filename,
        ),
      )
      true
    elsif max_image_size > 0 && filesize >= max_image_size
      @upload.errors.add(
        :base,
        I18n.t(
          "upload.images.too_large_humanized",
          max_size: ActiveSupport::NumberHelper.number_to_human_size(max_image_size),
        ),
      )
      true
    else
      false
    end
  end

  def clean_svg!
    doc = Nokogiri.XML(@file)
    doc.internal_subset&.remove
    doc.external_subset&.remove
    doc.xpath(svg_allowlist_xpath).remove
    doc.xpath("//@*[starts-with(name(), 'on')]").remove
    doc.traverse { |node| node.remove if node.type == Nokogiri::XML::Node::ENTITY_REF_NODE }
    doc
      .css("use")
      .each do |use_el|
        use_el.attribute_nodes.each do |attribute|
          next if attribute.name != "href" && attribute.name != "xlink:href"

          attribute.remove unless attribute.value.starts_with?("#")
        end
      end

    File.write(@file.path, doc.to_s)
    @file.rewind
  end

  def should_fix_orientation?
    # FastImage only detects orientation for JPEG among supported image uploads.
    # orientation is between 1 and 8, 1 being the default
    # cf. http://www.daveperrett.com/articles/2012/07/28/exif-orientation-handling-is-a-ghetto/
    @image_info.type == :jpeg && @image_info.orientation.to_i > 1
  end

  MAX_FIX_ORIENTATION_TIME = 5
  def fix_orientation!
    OptimizedImage.ensure_safe_paths!(@file.path)

    DiscourseVips.reencode_jpeg(
      input_path: @file.path,
      output_path: @file.path,
      quality: SiteSetting.ImageQuality.recompress_original_jpg_quality,
      timeout: MAX_FIX_ORIENTATION_TIME,
    )

    extract_image_info!
  end

  def should_crop?
    if %w[profile_background card_background custom_emoji].include?(@opts[:type]) && animated?
      return false
    end

    TYPES_TO_CROP.include?(@opts[:type])
  end

  def crop!
    max_pixel_ratio = Discourse::PIXEL_RATIOS.max
    filename_with_correct_ext = "image.#{@image_info.type}"

    case @opts[:type]
    when "avatar"
      width = height = Discourse.avatar_sizes.max
      OptimizedImage.resize(
        @file.path,
        @file.path,
        width,
        height,
        filename: filename_with_correct_ext,
      )
    when "profile_background"
      max_width = 850 * max_pixel_ratio
      width, height =
        ImageSizer.resize(
          @image_dimensions[0],
          @image_dimensions[1],
          max_width: max_width,
          max_height: max_width,
        )
      OptimizedImage.downsize(
        from: @file.path,
        to: @file.path,
        width: width,
        height: height,
        filename: filename_with_correct_ext,
      )
    when "card_background"
      max_width = 590 * max_pixel_ratio
      width, height =
        ImageSizer.resize(
          @image_dimensions[0],
          @image_dimensions[1],
          max_width: max_width,
          max_height: max_width,
        )
      OptimizedImage.downsize(
        from: @file.path,
        to: @file.path,
        width: width,
        height: height,
        filename: filename_with_correct_ext,
      )
    when "custom_emoji"
      OptimizedImage.downsize(
        from: @file.path,
        to: @file.path,
        width: 100,
        height: 100,
        filename: filename_with_correct_ext,
      )
    end

    extract_image_info!
  end

  def should_optimize?
    return true if animated_emoji_conversion_candidate?

    # GIF is too slow (plus, we'll soon be converting them to MP4)
    # Optimizing SVG is useless
    return false if @file.path =~ /\.(gif|svg)\z/i
    # Safeguard for large PNGs
    return pixels < 2_000_000 if @file.path =~ /\.png/i
    # Everything else is fine!
    true
  end

  def optimize!
    return convert_animated_emoji! if animated_emoji_conversion_candidate?

    OptimizedImage.ensure_safe_paths!(@file.path)
    FileHelper.optimize_image!(@file.path)
    extract_image_info!
  end

  def filesize
    @filesize || File.size?(@file.path).to_i
  end

  def max_image_size
    @max_image_size ||= SiteSetting.max_image_size_kb.kilobytes
  end

  def max_image_pixels
    @max_image_pixels ||= SiteSetting.max_image_megapixels * 1_000_000
  end

  def pixels
    @image_dimensions&.reduce(:*).to_i
  end

  def svg_allowlist_xpath
    @@svg_allowlist_xpath ||=
      "//*[#{ALLOWED_SVG_ELEMENTS.map { |e| "name()!='#{e}'" }.join(" and ")}]"
  end

  def add_metadata!
    @upload.for_private_message = true if @opts[:for_private_message]
    @upload.for_group_message = true if @opts[:for_group_message]
    @upload.for_theme = true if @opts[:for_theme]
    @upload.for_export = true if @opts[:for_export]
    @upload.for_site_setting = true if @opts[:for_site_setting]
    @upload.site_setting_name = @opts[:site_setting_name] if @opts[:site_setting_name]
    @upload.for_gravatar = true if @opts[:for_gravatar]
  end

  private

  def convert_png_to_jpeg?
    return false if SiteSetting.ImageQuality.png_to_jpg_quality == 100
    @opts[:pasted] || pixels > MIN_PIXELS_TO_CONVERT_TO_JPEG
  end

  def convert_png_to_jpeg!
    return if @opts[:type] == "topic_og_image"
    return if @opts[:for_site_setting] || ADMIN_ASSET_TYPES.include?(@opts[:type])
    return if filesize < MIN_CONVERT_TO_JPEG_BYTES_SAVED

    jpeg_tempfile = Tempfile.new(%w[image .jpg])

    from = @file.path
    to = jpeg_tempfile.path

    OptimizedImage.ensure_safe_paths!(from, to)

    DiscourseVips.png_to_jpeg(
      input_path: from,
      output_path: to,
      quality: SiteSetting.ImageQuality.png_to_jpg_quality,
      timeout: MAX_CONVERT_FORMAT_SECONDS,
    )

    new_size = File.size(jpeg_tempfile.path)

    keep_jpeg = new_size < filesize * MIN_CONVERT_TO_JPEG_SAVING_RATIO
    keep_jpeg &&= (filesize - new_size) > MIN_CONVERT_TO_JPEG_BYTES_SAVED

    if keep_jpeg
      @file.respond_to?(:close!) ? @file.close! : @file.close
      @file = jpeg_tempfile
      extract_image_info!
    end
  ensure
    jpeg_tempfile&.close! unless @file.equal?(jpeg_tempfile)
  end

  ANIMATED_EMOJI_MAX_DIMENSION = 128
  ANIMATED_EMOJI_WEBP_QUALITY = 80

  # Checked at both `should_optimize?` and `optimize!`: the generic optimize path admits non-candidates.
  def animated_emoji_conversion_candidate?
    @opts[:type] == "custom_emoji" && %i[gif webp].include?(@image_info.type) && animated?
  end

  def convert_animated_emoji!
    # Stay in the source format when webp is unauthorized, or the validator
    # would reject the converted upload; emoji uploaders are staff, so the
    # staff list counts.
    webp =
      [
        SiteSetting.authorized_extensions,
        SiteSetting.authorized_extensions_for_staff,
      ].any? { |list| list.include?("*") || list.downcase.split(/[|\s]+/).include?("webp") }
    output_format = webp ? "webp" : @image_info.type.to_s

    if output_format == @image_info.type.to_s &&
         @image_dimensions.max <= ANIMATED_EMOJI_MAX_DIMENSION
      return
    end

    converted = Tempfile.new(%W[image .#{output_format}])
    from = @file.path
    to = converted.path

    OptimizedImage.ensure_safe_paths!(from, to)

    # size: :down fits each frame in the box without upscaling or cropping
    DiscourseVips.thumbnail(
      input_path: from,
      output_path: to,
      input_format: @image_info.type.to_s,
      width: ANIMATED_EMOJI_MAX_DIMENSION,
      height: ANIMATED_EMOJI_MAX_DIMENSION,
      size: :down,
      quality: (ANIMATED_EMOJI_WEBP_QUALITY if webp),
      strip_metadata: SiteSetting.strip_image_metadata,
      animated: true,
      operation: :upload_animated_emoji_conversion,
      timeout: MAX_CONVERT_FORMAT_SECONDS,
    )

    # A codec swap must clearly win; a same-format resize must not regress
    if File.size(to) <= File.size(from) * (webp ? 0.9 : 1)
      @file.respond_to?(:close!) ? @file.close! : @file.close
      @file = converted
      extract_image_info!
    end
  rescue DiscourseVips::Error => error
    Rails.logger.warn(
      "Animated custom emoji optimization failed, keeping original: #{error.message}",
    )
  ensure
    converted&.close! unless @file.equal?(converted)
  end

  def animated?
    return @animated if @animated != nil

    @animated ||=
      begin
        is_animated = FastImage.animated?(@file)
        type = @image_info.type.to_s

        if is_animated != nil
          # FastImage will return nil if it cannot determine if animated
          is_animated
        elsif %w[gif webp].include?(type)
          # Only GIFs, WEBPs and a few other unsupported image types can be animated
          OptimizedImage.ensure_safe_paths!(@file.path)

          begin
            DiscourseVips.animated?(input_path: @file.path, timeout: Upload::MAX_IDENTIFY_SECONDS)
          rescue StandardError
            false
          end
        else
          false
        end
      end
  end

  def generate_fake_sha1_hash
    SecureRandom.hex(20)
  end
end
