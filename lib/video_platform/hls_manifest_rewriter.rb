# frozen_string_literal: true

module VideoPlatform
  # Rewrites relative URIs inside HLS (.m3u8) master and media playlists into
  # signed delivery URLs (Mode C: presigned S3 / signed local URLs) or
  # edge-token-augmented URLs (Mode B).
  class HlsManifestRewriter
    URI_ATTRIBUTE_REGEX = /URI="([^"]+)"/

    # Safely resolves a relative URI against the current playlist's relative path
    # within the asset's storage_prefix. Returns nil on traversal attempts or absolute URLs.
    def self.resolve_relative_path(current_playlist_rel_path, uri)
      return nil if uri.blank?
      return nil if uri.start_with?("http://", "https://", "//", "/")

      clean_uri = uri.split("?", 2).first
      base_dir = File.dirname(current_playlist_rel_path.to_s)
      combined = base_dir == "." ? clean_uri : File.join(base_dir, clean_uri)

      parts = []
      combined
        .split("/")
        .each do |segment|
          next if segment.empty? || segment == "."
          if segment == ".."
            return nil if parts.empty?
            parts.pop
          else
            parts << segment
          end
        end

      return nil if parts.empty?
      parts.join("/")
    end

    # Rewrites an HLS playlist string by invoking the block with `(resolved_relative_path, is_playlist)`
    # for each relative URI referenced in tag attributes (`URI="..."`) or media/variant lines.
    def self.rewrite(playlist_content, current_playlist_rel_path:)
      return "" if playlist_content.blank?

      lines =
        playlist_content.lines.map do |raw_line|
          line = raw_line.chomp

          if line.empty?
            line
          elsif line.start_with?("#")
            if line.include?("URI=\"")
              line.gsub(URI_ATTRIBUTE_REGEX) do |match|
                uri = Regexp.last_match(1)
                resolved = resolve_relative_path(current_playlist_rel_path, uri)
                if resolved
                  is_playlist = resolved.end_with?(".m3u8")
                  rewritten = yield(resolved, is_playlist)
                  rewritten ? %(URI="#{rewritten}") : match
                else
                  match
                end
              end
            else
              line
            end
          else
            resolved = resolve_relative_path(current_playlist_rel_path, line.strip)
            if resolved
              is_playlist = resolved.end_with?(".m3u8")
              yield(resolved, is_playlist) || line
            else
              line
            end
          end
        end

      "#{lines.join("\n")}\n"
    end
  end
end
