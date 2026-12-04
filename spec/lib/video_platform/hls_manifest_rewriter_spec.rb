# frozen_string_literal: true

RSpec.describe VideoPlatform::HlsManifestRewriter do
  describe ".resolve_relative_path" do
    it "resolves sibling and nested relative paths cleanly" do
      expect(described_class.resolve_relative_path("master.m3u8", "720p/index.m3u8")).to eq(
        "720p/index.m3u8",
      )
      expect(described_class.resolve_relative_path("720p/index.m3u8", "seg_0001.m4s")).to eq(
        "720p/seg_0001.m4s",
      )
      expect(described_class.resolve_relative_path("720p/index.m3u8", "../audio/index.m3u8")).to eq(
        "audio/index.m3u8",
      )
    end

    it "rejects path traversal escaping root and absolute URLs" do
      expect(described_class.resolve_relative_path("master.m3u8", "../secret.m4s")).to be_nil
      expect(described_class.resolve_relative_path("720p/index.m3u8", "../../etc/passwd")).to be_nil
      expect(
        described_class.resolve_relative_path("master.m3u8", "https://evil.example/a.m4s"),
      ).to be_nil
      expect(described_class.resolve_relative_path("master.m3u8", "/etc/passwd")).to be_nil
    end
  end

  describe ".rewrite" do
    it "rewrites master playlist media tags and variant playlist lines" do
      master = <<~M3U8
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Default",URI="audio/index.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720,AUDIO="audio"
        720p/index.m3u8
      M3U8

      rewritten =
        described_class.rewrite(
          master,
          current_playlist_rel_path: "master.m3u8",
        ) { |path, is_playlist| is_playlist ? "/signed/manifest/#{path}" : "/signed/seg/#{path}" }

      expect(rewritten).to include('URI="/signed/manifest/audio/index.m3u8"')
      expect(rewritten).to include("\n/signed/manifest/720p/index.m3u8\n")
    end

    it "rewrites CMAF init segment EXT-X-MAP and .m4s media segments" do
      media = <<~M3U8
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:4.000,
        seg_0001.m4s
        #EXTINF:4.000,
        seg_0002.m4s
        #EXT-X-ENDLIST
      M3U8

      rewritten =
        described_class.rewrite(
          media,
          current_playlist_rel_path: "720p/index.m3u8",
        ) do |path, is_playlist|
          expect(is_playlist).to eq(false)
          "https://s3.example/presigned/#{path}?sig=abc"
        end

      expect(rewritten).to include('URI="https://s3.example/presigned/720p/init.mp4?sig=abc"')
      expect(rewritten).to include("https://s3.example/presigned/720p/seg_0001.m4s?sig=abc")
      expect(rewritten).to include("https://s3.example/presigned/720p/seg_0002.m4s?sig=abc")
    end
  end
end
