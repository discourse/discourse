# frozen_string_literal: true

require "letter_avatar"

RSpec.describe LetterAvatar do
  describe ".cleanup_old" do
    it "removes stale cache directories" do
      cache_path = LetterAvatar.cache_path
      parent_path = File.dirname(cache_path)
      stale_path = File.join(parent_path, "stale")
      FileUtils.mkdir_p([cache_path, stale_path])

      described_class.cleanup_old

      expect(Dir.children(parent_path)).to contain_exactly(File.basename(cache_path))
    end
  end

  describe ".cached_path" do
    it "returns the cache path without creating directories" do
      identity = LetterAvatar::Identity.from_username("cached_path_probe")
      expected_dir = File.dirname(described_class.cached_path(identity, 45))
      FileUtils.rm_rf(expected_dir)

      path = described_class.cached_path(identity, 45)

      expect(path).to eq(File.join(expected_dir, "45.png"))
      expect(Dir.exist?(expected_dir)).to eq(false)
    end
  end

  describe ".cached_file" do
    let(:username) { "cached_file_probe" }
    let(:identity) { LetterAvatar::Identity.from_username(username) }

    before { FileUtils.rm_rf(File.dirname(described_class.cached_path(identity, 45))) }
    after { FileUtils.rm_rf(File.dirname(described_class.cached_path(identity, 45))) }

    it "returns nil when the avatar is not cached" do
      expect(described_class.cached_file(username, 45)).to eq(nil)
    end

    it "returns the cached path when present" do
      generated = described_class.generate(username, 45)

      expect(described_class.cached_file(username, 45)).to eq(generated)
    end

    it "clamps sizes larger than FULLSIZE" do
      generated = described_class.generate(username, LetterAvatar::FULLSIZE)

      expect(described_class.cached_file(username, LetterAvatar::FULLSIZE + 100)).to eq(generated)
    end
  end

  describe ".generate" do
    let(:username) { "A" }
    let(:identity) { LetterAvatar::Identity.from_username(username) }

    before { FileUtils.rm_rf(File.dirname(described_class.cached_path(identity, 45))) }
    after { FileUtils.rm_rf(File.dirname(described_class.cached_path(identity, 45))) }

    it "generates a PNG avatar with the requested dimensions" do
      avatar_size = 45
      generated_path = described_class.generate(username, avatar_size, cache: false)

      expect(FastImage.type(generated_path)).to eq(:png)
      expect(FastImage.size(generated_path)).to eq([avatar_size, avatar_size])
    end

    it "skips DistributedMutex and FileUtils.mkdir_p on a warm cache hit" do
      expected_path = described_class.generate(username, 45)
      allow(DistributedMutex).to receive(:synchronize).and_call_original
      allow(FileUtils).to receive(:mkdir_p).and_call_original

      expect(described_class.generate(username, 45)).to eq(expected_path)
      expect(DistributedMutex).not_to have_received(:synchronize)
      expect(FileUtils).not_to have_received(:mkdir_p)
    end

    it "scopes the distributed mutex lock key to version, letter, and color" do
      expected_key =
        "letter_avatar_#{described_class.version}_#{identity.letter}_#{identity.color.join("_")}"
      allow(DistributedMutex).to receive(:synchronize).and_call_original

      described_class.generate(username, 45)

      expect(DistributedMutex).to have_received(:synchronize).with(expected_key)
    end

    it "publishes resized avatars atomically" do
      target_path = described_class.cached_path(identity, 45)
      existed_after_resize = nil

      allow(OptimizedImage).to receive(:resize).and_wrap_original do |original, *args|
        result = original.call(*args)
        existed_after_resize = File.exist?(target_path)
        result
      end

      described_class.generate(username, 45)

      expect(existed_after_resize).to eq(false)
      expect(File.exist?(target_path)).to eq(true)
    end

    it "raises and cleans up staged output when resize fails" do
      failed_path = described_class.cached_path(identity, 64)
      allow(OptimizedImage).to receive(:resize) do |_from, staged_path, _width, _height|
        File.write(staged_path, "partial")
        false
      end

      expect { described_class.generate(username, 64) }.to raise_error(
        RuntimeError,
        /Failed to resize letter avatar/,
      )
      expect(File.exist?(failed_path)).to eq(false)
      expect(Dir.children(File.dirname(failed_path))).to contain_exactly(
        File.basename(described_class.fullsize_path(identity)),
      )
    end

    it "publishes cold FULLSIZE avatars atomically" do
      fullsize_target = described_class.fullsize_path(identity)
      existed_after_resize = nil

      allow(OptimizedImage).to receive(:resize).and_wrap_original do |original, *args|
        result = original.call(*args)
        existed_after_resize = File.exist?(fullsize_target)
        result
      end

      generated_fullsize = described_class.generate(username, LetterAvatar::FULLSIZE)

      expect(existed_after_resize).to eq(false)
      expect(generated_fullsize).to eq(fullsize_target)
      expect(FastImage.type(generated_fullsize)).to eq(:png)
      expect(FastImage.size(generated_fullsize)).to eq(
        [LetterAvatar::FULLSIZE, LetterAvatar::FULLSIZE],
      )
    end

    it "clamps sizes larger than FULLSIZE" do
      clamped_path = described_class.generate(username, LetterAvatar::FULLSIZE + 120)

      expect(clamped_path).to eq(described_class.fullsize_path(identity))
      expect(FastImage.type(clamped_path)).to eq(:png)
      expect(FastImage.size(clamped_path)).to eq([LetterAvatar::FULLSIZE, LetterAvatar::FULLSIZE])
    end
  end
end
