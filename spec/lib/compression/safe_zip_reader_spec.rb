# frozen_string_literal: true

require "compression/safe_zip_reader"

RSpec.describe Compression::SafeZipReader do
  let(:temp_folder) do
    path = "#{Pathname.new(Dir.tmpdir).realpath}/#{SecureRandom.hex}"
    FileUtils.mkdir(path)
    path
  end

  let(:zip_path) { File.join(temp_folder, "archive.zip") }

  after { FileUtils.rm_rf(temp_folder) }

  def create_zip(entries)
    Zip::File.open(zip_path, create: true) do |zip_file|
      entries.each do |name, content|
        zip_file.get_output_stream(name) { |stream| stream.write(content) }
      end
    end
  end

  it "reads an entry within the configured limits" do
    create_zip("document.xml" => "hello")

    described_class.open(zip_path, max_entries: 10, max_total_bytes: 100) do |zip|
      expect(zip.read_entry("document.xml", max_bytes: 10)).to eq("hello")
      expect(zip.remaining_total_bytes).to eq(95)
    end
  end

  it "returns nil for missing entries" do
    create_zip("document.xml" => "hello")

    described_class.open(zip_path) do |zip|
      expect(zip.read_entry("missing.xml", max_bytes: 10)).to be_nil
    end
  end

  it "raises for missing required entries" do
    create_zip("document.xml" => "hello")

    described_class.open(zip_path) do |zip|
      expect { zip.read_entry("missing.xml", max_bytes: 10, required: true) }.to raise_error(
        described_class::MissingEntryError,
      )
    end
  end

  it "raises when an entry exceeds its per-entry limit" do
    create_zip("document.xml" => "hello")

    described_class.open(zip_path) do |zip|
      expect { zip.read_entry("document.xml", max_bytes: 4) }.to raise_error(
        described_class::EntryTooLargeError,
      )
    end
  end

  it "raises when reads exceed the total inflated byte budget" do
    create_zip("a.xml" => "hello", "b.xml" => "world")

    described_class.open(zip_path, max_total_bytes: 6) do |zip|
      expect(zip.read_entry("a.xml", max_bytes: 10)).to eq("hello")
      expect { zip.read_entry("b.xml", max_bytes: 10) }.to raise_error(
        described_class::EntryTooLargeError,
      )
    end
  end

  it "raises when the archive has too many entries before opening the archive" do
    create_zip("a.xml" => "a", "b.xml" => "b")
    allow(Zip::File).to receive(:open).and_call_original

    expect { described_class.open(zip_path, max_entries: 1) { nil } }.to raise_error(
      described_class::TooManyEntriesError,
    )
    expect(Zip::File).not_to have_received(:open)
  end

  it "rejects archives whose declared entry count exceeds the central directory size" do
    if !Zip.respond_to?(:validate_declared_number_of_entries=)
      skip "rubyzip does not support validate_declared_number_of_entries"
    end

    create_zip("a.xml" => "a")
    raw = File.binread(zip_path)
    eocd_offset = raw.rindex("PK\x05\x06")
    raw[eocd_offset + 8, 4] = [10, 10].pack("vv")
    File.binwrite(zip_path, raw)

    expect { described_class.open(zip_path, max_entries: 100) { nil } }.to raise_error(
      Zip::EntryNumberMismatchError,
    )
  end

  it "rejects archives with overlapping entry offsets" do
    create_zip("a.xml" => "hello", "b.xml" => "world")
    raw = File.binread(zip_path)
    first_cd = raw.index("PK\x01\x02")
    second_cd = raw.index("PK\x01\x02", first_cd + 4)
    raw[second_cd + 42, 4] = [0].pack("V")
    File.binwrite(zip_path, raw)

    expect { described_class.open(zip_path) { nil } }.to raise_error(
      described_class::SuspiciousEntryError,
      /overlapping entries/,
    )
  end

  it "rejects non-empty entries with zero compressed size" do
    create_zip("a.xml" => "hello")
    raw = File.binread(zip_path)
    cd = raw.index("PK\x01\x02")
    raw[cd + 20, 4] = [0].pack("V")
    File.binwrite(zip_path, raw)

    expect do
      described_class.open(zip_path) { |zip| zip.read_entry("a.xml", max_bytes: 100) }
    end.to raise_error(described_class::SuspiciousEntryError, /invalid compressed size/)
  end

  describe "root prefix handling" do
    it "resolves entries nested under a single root directory, ignoring macOS metadata entries" do
      create_zip(
        "cats/emojis.csv" => "csv",
        "cats/smile.png" => "png",
        "__MACOSX/._cats" => "junk",
        "__MACOSX/cats/._emojis.csv" => "junk",
        ".DS_Store" => "junk",
      )

      described_class.open(zip_path) do |zip|
        expect(zip.read_entry("emojis.csv", max_bytes: 10)).to eq("csv")
        expect(zip.read_entry("smile.png", max_bytes: 10)).to eq("png")
      end
    end

    it "still resolves entries by their exact nested name" do
      create_zip("cats/emojis.csv" => "csv")

      described_class.open(zip_path) do |zip|
        expect(zip.read_entry("cats/emojis.csv", max_bytes: 10)).to eq("csv")
      end
    end

    it "does not apply a prefix when entries span multiple top-level names" do
      create_zip("cats/emojis.csv" => "csv", "dogs/emojis.csv" => "csv")

      described_class.open(zip_path) do |zip|
        expect(zip.read_entry("emojis.csv", max_bytes: 10)).to be_nil
      end
    end

    it "does not treat a lone root-level file as a prefix" do
      create_zip("emojis.csv" => "csv")

      described_class.open(zip_path) do |zip|
        expect(zip.read_entry("emojis.csv", max_bytes: 10)).to eq("csv")
        expect(zip.read_entry("missing.csv", max_bytes: 10)).to be_nil
      end
    end
  end

  it "streams entries to files within the configured limits" do
    create_zip("document.xml" => "hello")

    Tempfile.create("safe-zip-reader") do |tempfile|
      described_class.open(zip_path) do |zip|
        zip.stream_entry_to_file("document.xml", tempfile, max_bytes: 10)
      end

      tempfile.rewind
      expect(tempfile.read).to eq("hello")
    end
  end
end
