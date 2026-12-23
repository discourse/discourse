# frozen_string_literal: true

module HasUrl
  extend ActiveSupport::Concern

  class_methods do
    def extract_url(url)
      url.match(self::URL_REGEX)
    end

    def extract_sha1(path)
      data = extract_url(path)
      return if data.blank?

      sha1 = data[2]
      return if sha1&.length != Upload::SHA1_LENGTH

      sha1
    end

    def get_from_url(url)
      return if url.blank?

      uri =
        begin
          URI(UrlHelper.unencode(url))
        rescue URI::Error
        end

      return if uri&.path.blank?
      data = extract_url(uri.path)

      if data.blank?
        result = nil
        result ||= find_by(url: uri.path)
        return result
      end

      result = nil

      if name == "Upload"
        sha1 = data[2]
        result = find_by(sha1: sha1) if sha1&.length == Upload::SHA1_LENGTH
      end

      result || find_by(url: stored_url_candidates(uri:, path: data[1]))
    end

    def get_from_urls(upload_urls)
      urls = []
      sha1s = []

      upload_urls.each do |url|
        next if url.blank?

        uri =
          begin
            URI(UrlHelper.unencode(url))
          rescue URI::Error
          end

        next if uri&.path.blank?
        urls << uri.path

        if data = extract_url(uri.path).presence
          urls << data[1]
          sha1s << data[2] if name == "Upload"
        end
      end

      where(url: urls).or(where(sha1: sha1s))
    end

    private

    def stored_url_candidates(uri:, path:)
      store = Discourse.store
      upload_path = File.join("/", store.upload_path, path)
      scheme_relative_url = uri.to_s[%r{\A[^/?#]*(//[^?#]+)}, 1]
      cdn_paths =
        [Discourse.asset_host, SiteSetting.Upload.s3_cdn_url].map do |cdn_url|
          cdn_url.to_s[%r{//[^/]+(/.*)}, 1].to_s
        end
      secure_paths =
        %w[secure-uploads secure-media-uploads].map { |route| "#{Discourse.base_path}/#{route}" }
      unprefixed_paths = [*cdn_paths, *secure_paths].map { |prefix| uri.path.delete_prefix(prefix) }
      candidates = [scheme_relative_url, "#{Discourse.base_path}#{upload_path}", *unprefixed_paths]

      if store.external?
        folders = ["", store.s3_bucket_folder_path.to_s]

        folders.product([path, upload_path, *unprefixed_paths]) do |folder, key|
          candidates << File.join(store.absolute_base_url, folder, key)
        end
      end

      candidates.compact
    end
  end
end
