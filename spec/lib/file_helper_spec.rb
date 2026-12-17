# frozen_string_literal: true

require "file_helper"

RSpec.describe FileHelper do
  let(:url) { "https://eviltrout.com/trout.png" }
  let(:png) { File.read("#{Rails.root.join("spec/fixtures/images/cropped.png")}") }

  before do
    stub_request(:any, %r{https://eviltrout.com})
    stub_request(:get, url).to_return(body: png)
  end

  describe "download" do
    it "downloads the entire file at the caller's limit above the default HTTP cap" do
      WebMock.enable!(except: [:final_destination])
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(["127.0.0.1"])
      size = 6.megabytes
      gzip = ActiveSupport::Gzip.compress("x" * (size - 1) + "z")
      server = TCPServer.new("127.0.0.1", 0)
      responder =
        Thread.new do
          client = server.accept
          client.readpartial(4096)
          client.write(
            "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: #{gzip.bytesize}\r\n\r\n",
          )
          client.write(gzip)
        ensure
          client&.close
        end

      file =
        FileHelper.download(
          "http://example.com:#{server.addr[1]}/image.jpg",
          max_file_size: size,
          tmp_file_name: "image",
          validate_uri: false,
        )

      expect(file.size).to eq(size)
      file.seek(-1, IO::SEEK_END)
      expect(file.read).to eq("z")
    ensure
      file&.close!
      responder&.kill&.join
      server&.close
      WebMock.enable!
    end

    it "correctly raises an HTTP error if it gets a 404 even with redirect" do
      url = "http://fourohfour.com/404"
      stub_request(:get, url).to_return(status: 404, body: "404")

      expect do
        FileHelper.download(
          url,
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
          follow_redirect: true,
        )
      rescue => e
        expect(e.status).to eq(404)
        raise
      end.to raise_error(FinalDestination::HTTPError, "404 Error")
    end

    it "exposes the response headers on the raised error" do
      url = "http://toomany.com/429"
      stub_request(:get, url).to_return(status: 429, headers: { "Retry-After" => "120" })

      expect do
        FileHelper.download(url, max_file_size: 10_000, tmp_file_name: "trouttmp")
      rescue => e
        expect(e.headers["retry-after"]).to eq("120")
        raise
      end.to raise_error(FinalDestination::HTTPError, "429 Error")
    end

    it "does not follow redirects if instructed not to" do
      url2 = "https://test.com/image.png"
      stub_request(:get, url).to_return(status: 302, body: "", headers: { location: url2 })

      missing =
        FileHelper.download(
          url,
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
          follow_redirect: false,
        )

      expect(missing).to eq(nil)
    end

    it "does follow redirects if instructed to" do
      url2 = "https://test.com/image.png"
      stub_request(:get, url).to_return(status: 302, body: "", headers: { location: url2 })
      stub_request(:get, url2).to_return(status: 200, body: "i am the body")

      begin
        found =
          FileHelper.download(
            url,
            max_file_size: 10_000,
            tmp_file_name: "trouttmp",
            follow_redirect: true,
          )

        expect(found.read).to eq("i am the body")
      ensure
        found&.close
        found&.unlink
      end
    end

    it "correctly raises an HTTP error if it gets a 404" do
      url = "http://fourohfour.com/404"

      stub_request(:get, url).to_return(status: 404, body: "404")

      expect do
        FileHelper.download(
          url,
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
          follow_redirect: false,
        )
      rescue => e
        expect(e.status).to eq(404)
        raise
      end.to raise_error(FinalDestination::HTTPError)
    end

    it "returns a file with the image" do
      tmpfile = FileHelper.download(url, max_file_size: 10_000, tmp_file_name: "trouttmp")

      expect(Base64.encode64(tmpfile.read)).to eq(Base64.encode64(png))
    ensure
      tmpfile&.close
      tmpfile&.unlink
    end

    it "works with a protocol relative url" do
      tmpfile =
        FileHelper.download(
          "//eviltrout.com/trout.png",
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
        )

      expect(Base64.encode64(tmpfile.read)).to eq(Base64.encode64(png))
    ensure
      tmpfile&.close
      tmpfile&.unlink
    end

    describe "when max_file_size is exceeded" do
      it "returns nil" do
        tmpfile =
          FileHelper.download(
            "//eviltrout.com/trout.png",
            max_file_size: 1,
            tmp_file_name: "trouttmp",
          )

        expect(tmpfile).to eq(nil)
      end

      it "discards a download that stops before the end of the file" do
        response = Net::HTTPOK.new("1.1", "200", "OK")
        FinalDestination
          .any_instance
          .stubs(:get)
          .yields(response, "01234", URI("https://eviltrout.com/trout.png"))
          .returns(nil)

        tmpfile =
          FileHelper.download(
            "//eviltrout.com/trout.png",
            max_file_size: 10_000,
            tmp_file_name: "trouttmp",
          )

        expect(tmpfile).to be_nil
      end

      it "is able to retain the tmpfile" do
        tmpfile =
          FileHelper.download(
            "//eviltrout.com/trout.png",
            max_file_size: 1,
            tmp_file_name: "trouttmp",
            retain_on_max_file_size_exceeded: true,
          )

        expect(tmpfile.closed?).to eq(false)
      ensure
        tmpfile&.close
        tmpfile&.unlink
      end
    end

    it "enforces total_timeout and discards partial data when exceeded" do
      WebMock.enable!(except: [:final_destination])
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(["127.0.0.1"])
      server = TCPServer.new("127.0.0.1", 0)
      responder =
        Thread.new do
          client = server.accept
          client.readpartial(4096)
          client.write(
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5000\r\n\r\npartial",
          )
          40.times do
            sleep 0.05
            client.write("x")
          end
        rescue IOError, Errno::EPIPE, Errno::ECONNRESET
          nil
        ensure
          client&.close
        end

      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      tmpfile =
        FileHelper.download(
          "http://example.com:#{server.addr[1]}/slow.txt",
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
          validate_uri: false,
          total_timeout: 0.3,
        )
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at

      expect(tmpfile).to be_nil
      expect(elapsed).to be < 0.8
    ensure
      tmpfile&.close!
      responder&.kill&.join
      server&.close
      WebMock.enable!
    end

    it "closes and unlinks the tempfile when the download raises mid-body" do
      response = Net::HTTPOK.new("1.1", "200", "OK")
      created_tempfile = nil
      allow(Tempfile).to receive(:new).and_wrap_original do |method, *args, **kwargs|
        created_tempfile = method.call(*args, **kwargs)
      end
      allow_any_instance_of(FinalDestination).to receive(:get) do |_fd, &block|
        block.call(response, "01234", URI("https://eviltrout.com/trout.png"))
        raise Errno::ECONNRESET
      end

      expect do
        FileHelper.download(
          "//eviltrout.com/trout.png",
          max_file_size: 10_000,
          tmp_file_name: "trouttmp",
        )
      end.to raise_error(Errno::ECONNRESET)
      expect(created_tempfile).to be_closed
      expect(created_tempfile.path).to be_nil
    end

    describe "when url is a jpeg" do
      let(:url) { "https://eviltrout.com/trout.jpg" }

      it "prefers the response content type" do
        stub_request(:get, url).to_return(body: png, headers: { "content-type": "image/png" })

        tmpfile = FileHelper.download(url, max_file_size: 10_000, tmp_file_name: "trouttmp")

        expect(File.extname(tmpfile)).to eq(".png")
      ensure
        tmpfile&.close
        tmpfile&.unlink
      end
    end
  end

  describe ".contained_path" do
    it "returns the expanded path when it is inside one of the directories" do
      expect(FileHelper.contained_path("/a/b/../c/d", "/x", "/a/c")).to eq("/a/c/d")
    end

    it "returns nil when the path is outside of the directories" do
      expect(FileHelper.contained_path("/a/c", "/a/c")).to be_nil
      expect(FileHelper.contained_path("/a/cd/e", "/a/c")).to be_nil
      expect(FileHelper.contained_path("/a/c/../d", "/a/c")).to be_nil
    end
  end

  describe ".contained_path_without_symlinks" do
    it "allows a symlinked root but rejects symlinked files and directories beneath it" do
      Dir.mktmpdir do |directory|
        target = File.join(directory, "storage")
        root = File.join(directory, "uploads")
        FileUtils.mkdir_p(File.join(target, "original"))
        File.symlink(target, root)
        File.symlink(File.join(target, "original"), File.join(target, "alias"))
        File.symlink(File.join(target, "original/file.png"), File.join(target, "alias.png"))

        path = File.join(root, "original/file.png")
        expect(FileHelper.contained_path_without_symlinks(path, root)).to eq(path)
        expect(
          FileHelper.contained_path_without_symlinks(File.join(root, "alias/file.png"), root),
        ).to be_nil
        expect(
          FileHelper.contained_path_without_symlinks(File.join(root, "alias.png"), root),
        ).to be_nil
      end
    end
  end

  describe ".optimize_image!" do
    def with_optimizer_input(fixture)
      Tempfile.create(["optimizer-spec-", File.extname(fixture)]) do |file|
        FileUtils.cp(file_from_fixtures(fixture).path, file.path)
        yield file.path
      end
    end

    it "reduces PNG size" do
      with_optimizer_input("large_and_unoptimized.png") do |path|
        original_size = File.size(path)

        expect(described_class.optimize_image!(path)).to eq(path)

        expect(File.size(path)).to be < original_size
        expect(FastImage.type(path)).to eq(:png)
      end
    end

    it "keeps the input intact if replacing the optimized image fails" do
      with_optimizer_input("large_and_unoptimized.png") do |path|
        original = File.binread(path)
        File.stubs(:rename).raises(Errno::EACCES)

        expect { described_class.optimize_image!(path) }.to raise_error(Errno::EACCES)

        expect(File.binread(path)).to eq(original)
      end
    end

    it "reduces PNG size further when quantization is enabled" do
      with_optimizer_input("large_and_unoptimized.png") do |path|
        original = File.binread(path)
        described_class.optimize_image!(path)
        lossless_size = File.size(path)
        File.binwrite(path, original)

        described_class.optimize_image!(path, allow_pngquant: true)

        expect(File.size(path)).to be < lossless_size
        expect(FastImage.type(path)).to eq(:png)
      end
    end

    it "optimizes JPEGs with the configured metadata policy" do
      with_optimizer_input("unoptimized_with_metadata.jpg") do |path|
        original = File.binread(path)
        SiteSetting.composer_media_optimization_image_enabled = false
        SiteSetting.strip_image_metadata = false
        described_class.optimize_image!(path)
        expect(File.binread(path)).to include("Exif")
        expect(File.size(path)).to be < original.bytesize

        File.binwrite(path, original)
        SiteSetting.strip_image_metadata = true
        described_class.optimize_image!(path)
        expect(File.binread(path)).not_to include("Exif")
        expect(FastImage.type(path)).to eq(:jpeg)
        expect(File.size(path)).to be < original.bytesize
      end
    end

    it "keeps the input when optimization fails or cannot reduce its size" do
      with_optimizer_input("logo.png") do |path|
        described_class.optimize_image!(path)
        optimized = File.binread(path)

        expect(described_class.optimize_image!(path)).to be_nil
        expect(File.binread(path)).to eq(optimized)

        invalid_png = "\x89PNG\r\n\x1a\n".b
        File.binwrite(path, invalid_png)

        expect(described_class.optimize_image!(path)).to be_nil
        expect(File.binread(path)).to eq(invalid_png)
      end
    end

    it "emits one image-processing measurement" do
      SiteSetting.instrument_image_processing = true
      with_optimizer_input("large_and_unoptimized.png") do |path|
        events =
          DiscourseEvent.track_events(:image_processing_finished) do
            expect(described_class.optimize_image!(path)).to eq(path)
          end

        expect(events.size).to eq(1)
        payload = events.first[:params].first
        expect(payload.except(:duration_seconds)).to eq(operation: "image_optim", success: true)
        expect(payload[:duration_seconds]).to be >= 0
      end
    end
  end

  describe "inline safety checks" do
    describe ".is_inline_safe?" do
      it "returns true for non-SVG images" do
        expect(FileHelper.is_inline_safe?("image.png")).to eq(true)
        expect(FileHelper.is_inline_safe?("photo.jpg")).to eq(true)
        expect(FileHelper.is_inline_safe?("photo.jpeg")).to eq(true)
        expect(FileHelper.is_inline_safe?("image.gif")).to eq(true)
        expect(FileHelper.is_inline_safe?("picture.webp")).to eq(true)
        expect(FileHelper.is_inline_safe?("icon.ico")).to eq(true)
      end

      it "returns true for PDFs" do
        expect(FileHelper.is_inline_safe?("document.pdf")).to eq(true)
        expect(FileHelper.is_inline_safe?("DOCUMENT.PDF")).to eq(true)
      end

      it "returns true for video files" do
        expect(FileHelper.is_inline_safe?("video.mp4")).to eq(true)
        expect(FileHelper.is_inline_safe?("movie.webm")).to eq(true)
        expect(FileHelper.is_inline_safe?("clip.mov")).to eq(true)
        expect(FileHelper.is_inline_safe?("VIDEO.AVI")).to eq(true)
      end

      it "returns true for audio files" do
        expect(FileHelper.is_inline_safe?("song.mp3")).to eq(true)
        expect(FileHelper.is_inline_safe?("audio.ogg")).to eq(true)
        expect(FileHelper.is_inline_safe?("podcast.m4a")).to eq(true)
        expect(FileHelper.is_inline_safe?("MUSIC.WAV")).to eq(true)
      end

      it "returns false for SVG" do
        expect(FileHelper.is_inline_safe?("image.svg")).to eq(false)
        expect(FileHelper.is_inline_safe?("IMAGE.SVG")).to eq(false)
      end

      it "returns false for HTML files" do
        expect(FileHelper.is_inline_safe?("page.html")).to eq(false)
        expect(FileHelper.is_inline_safe?("page.htm")).to eq(false)
      end

      it "returns false for XML files" do
        expect(FileHelper.is_inline_safe?("data.xml")).to eq(false)
      end

      it "returns false for text files" do
        expect(FileHelper.is_inline_safe?("readme.txt")).to eq(false)
      end

      it "returns false for JavaScript files" do
        expect(FileHelper.is_inline_safe?("script.js")).to eq(false)
      end
    end

    describe ".inline_safe_files" do
      it "includes non-SVG images" do
        safe_files = FileHelper.inline_safe_files
        expect(safe_files).to include("png", "jpg", "jpeg", "gif", "webp", "ico")
      end

      it "includes PDF" do
        expect(FileHelper.inline_safe_files).to include("pdf")
      end

      it "includes video files" do
        safe_files = FileHelper.inline_safe_files
        expect(safe_files).to include("mp4", "webm", "mov", "avi")
      end

      it "includes audio files" do
        safe_files = FileHelper.inline_safe_files
        expect(safe_files).to include("mp3", "ogg", "m4a", "wav")
      end

      it "excludes SVG" do
        expect(FileHelper.inline_safe_files).not_to include("svg")
      end

      it "only contains extensions that map to a non-scriptable content type" do
        scriptable_content_types = %w[
          text/html
          application/xhtml+xml
          image/svg+xml
          application/xml
          text/xml
        ]

        offenders =
          FileHelper.inline_safe_files.select do |extension|
            content_type = MiniMime.lookup_by_filename("file.#{extension}")&.content_type
            next false if content_type.blank?

            scriptable_content_types.include?(content_type) ||
              content_type.match?(/(java|ecma)script/)
          end

        expect(offenders).to be_empty
      end
    end
  end
end
