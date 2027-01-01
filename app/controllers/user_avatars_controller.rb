# frozen_string_literal: true

class UserAvatarsController < ApplicationController
  skip_before_action :preload_json,
                     :initialize_application_layout_preloader,
                     :handle_theme,
                     :redirect_to_login_if_required,
                     :redirect_to_profile_if_required,
                     :check_xhr,
                     :verify_authenticity_token,
                     only: %i[show show_letter show_proxy_letter]

  before_action :is_asset_path, :apply_cdn_headers, only: %i[show show_letter show_proxy_letter]
  skip_after_action :ensure_vary_header,
                    :perform_refresh_session,
                    :set_cross_origin_opener_policy_header,
                    :add_early_hint_header,
                    only: %i[show show_letter show_proxy_letter]

  def refresh_gravatar
    user = User.find_by(username_lower: params[:username].downcase)
    guardian.ensure_can_edit_avatar!(user)

    hijack do
      avatar = user.user_avatar || user.create_user_avatar
      avatar.update_gravatar!
      upload_id = avatar.gravatar_upload_id

      render json: {
               gravatar_upload_id: upload_id,
               gravatar_avatar_template:
                 upload_id && User.avatar_template(user.username, upload_id),
             }
    end
  end

  def show_proxy_letter
    if SiteSetting.external_system_avatars_url !~ %r{\A/letter_avatar_proxy}
      raise Discourse::NotFound
    end

    params.require(:letter)
    params.require(:color)
    params.require(:version)
    params.require(:size)

    # Don't try to proxy avatars in tests. The timeout could block the single worker. (QUnit case)
    return render_blank if disable_proxy?

    hijack do
      proxy_avatar(
        "https://avatars.discourse-cdn.com/#{params[:version]}/letter/#{params[:letter]}/#{params[:color]}/#{params[:size]}.png",
        Time.new(1990, 01, 01),
      )
    rescue FinalDestination::HTTPError
      render_blank
    end
  end

  def show_letter
    params.require(:username)
    params.require(:version)
    params.require(:size)

    no_cookies

    return render_blank if params[:version] != LetterAvatar.version

    username = params[:username].to_s
    size = params[:size].to_i

    if (image = LetterAvatar.cached_file(username, size))
      begin
        return send_letter_avatar(image)
      rescue Errno::ENOENT
      end
    end

    hijack do
      image = LetterAvatar.generate(username, size)
      send_letter_avatar(image)
    end
  end

  def show
    # we need multisite support to keep a single origin pull for CDNs
    RailsMultisite::ConnectionManagement.with_hostname(
      params[:hostname],
      raise_on_missing: false,
    ) { hijack { show_in_site(params[:hostname]) } }
  end

  protected

  def show_in_site(hostname)
    username = params[:username].to_s
    return render_blank unless user = User.find_by(username_lower: username.downcase)

    upload_id, version = params[:version].split("_")

    version = (version || OptimizedImage::VERSION).to_i

    # old versions simply get new avatar
    return render_blank if version > OptimizedImage::VERSION

    upload_id = upload_id.to_i
    return render_blank if upload_id <= 0

    size = params[:size].to_i
    return render_blank if size < 8 || size > 1000

    if !Discourse.avatar_sizes.include?(size) && Discourse.store.external?
      closest = Discourse.avatar_sizes.to_a.min { |a, b| (size - a).abs <=> (size - b).abs }
      avatar_url =
        UserAvatar.local_avatar_url(
          hostname,
          user.encoded_username(lower: true),
          upload_id,
          closest,
        )
      return redirect_to cdn_path(avatar_url), allow_other_host: true
    end

    upload = user.find_avatar_upload(upload_id)

    if user.uploaded_avatar && !upload
      avatar_url =
        UserAvatar.local_avatar_url(
          hostname,
          user.encoded_username(lower: true),
          user.uploaded_avatar_id,
          size,
        )
      return redirect_to cdn_path(avatar_url), allow_other_host: true
    elsif upload && optimized = get_optimized_image(upload, size)
      if optimized.local?
        image = Discourse.store.download(optimized)
      elsif GlobalSetting.redirect_avatar_requests
        return redirect_s3_avatar(Discourse.store.cdn_url(optimized.url))
      else
        return proxy_avatar(Discourse.store.cdn_url(optimized.url), upload.created_at)
      end
    end

    if image
      response.headers["Last-Modified"] = File.ctime(image).httpdate
      response.headers["Content-Length"] = File.size(image).to_s
      immutable_for 1.year

      if optimized.is_a?(Upload) && !FileHelper.is_inline_safe?(optimized.original_filename)
        send_file image, disposition: "attachment"
      else
        send_file image, disposition: nil
      end
    else
      render_blank
    end
  rescue FinalDestination::HTTPError
    render_blank
  end

  # Allow plugins to overwrite max file size value
  def max_file_size
    1.megabyte
  end

  PROXY_PATH = Rails.root + "tmp/avatar_proxy"
  PROXY_CACHE_MAX_ENTRIES = 10_000
  PROXY_CACHE_EVICT_COUNT = 1000

  def proxy_avatar(url, last_modified)
    url = (SiteSetting.force_https ? "https:" : "http:") + url if url[0..1] == "//"

    sha = Digest::SHA1.hexdigest(url)
    filename = "#{sha}#{File.extname(url)}"
    path = "#{PROXY_PATH}/#{filename}"

    unless File.exist? path
      FileUtils.mkdir_p PROXY_PATH
      tmp =
        begin
          FileHelper.download(
            url,
            max_file_size: max_file_size,
            read_timeout: 10,
            tmp_file_name: filename,
            follow_redirect: true,
          )
        rescue FinalDestination::RequestError
          nil
        end

      return render_blank if tmp.nil?

      FileUtils.mv tmp.path, path
      DiskCacheEviction.evict(
        dir: PROXY_PATH,
        max_entries: PROXY_CACHE_MAX_ENTRIES,
        evict_count: PROXY_CACHE_EVICT_COUNT,
      )
    end

    response.headers["Last-Modified"] = last_modified.httpdate
    response.headers["Content-Length"] = File.size(path).to_s
    immutable_for(1.year)

    if !FileHelper.is_inline_safe?(filename)
      send_file path, disposition: "attachment"
    else
      send_file path, disposition: nil
    end
  rescue Errno::ENOENT, ActionController::MissingFile
    render_blank
  end

  def redirect_s3_avatar(url)
    response.cache_control[:max_age] = 1.hour.to_i
    response.cache_control[:public] = true
    response.cache_control[:extras] = ["immutable", "stale-while-revalidate=#{1.day.to_i}"]
    redirect_to url, allow_other_host: true
  end

  # this protects us from a DoS
  def render_blank
    path = Rails.root + "public/images/avatar.png"
    expires_in 10.minutes, public: true
    response.headers["Last-Modified"] = Time.new(1990, 01, 01).httpdate
    response.headers["Content-Length"] = File.size(path).to_s
    send_file path, disposition: nil
  end

  def get_optimized_image(upload, size)
    return if !upload
    return upload if upload.extension == "svg"

    upload.get_optimized_image(size, size)
  end

  def disable_proxy?
    Rails.env.test?
  end

  private

  def send_letter_avatar(image)
    last_modified, data = File.open(image, "rb") { |file| [file.stat.ctime.httpdate, file.read] }

    response.headers["Last-Modified"] = last_modified
    response.headers["Content-Length"] = data.bytesize.to_s
    immutable_for(1.year)
    send_data data, type: "image/png", disposition: nil
  end
end
