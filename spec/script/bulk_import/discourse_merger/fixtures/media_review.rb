# frozen_string_literal: true

# Run inside the fixture_source database after the isolated merge verification.
require_relative "/var/www/discourse/script/bulk_import/discourse_merger/planner"
require_relative "/var/www/discourse/script/bulk_import/discourse_merger/inventory"
require_relative "/var/www/discourse/script/bulk_import/discourse_merger/media_review"
require_relative "/var/www/discourse/script/bulk_import/discourse_merger/reference_review"

module MediaReviewFixture
  extend self
  include BulkImport::DiscourseMerge

  def upload(directory, content, recorded, filename, extension, present: true)
    key = "original/1X/#{recorded}.#{extension}"
    path = directory.join(key)
    path.dirname.mkpath
    path.binwrite(content) if present
    Upload
      .insert_all!(
        [
          {
            user_id: -1,
            original_filename: filename,
            filesize: content.bytesize,
            sha1: recorded,
            extension: extension,
            url: "/uploads/default/#{key}",
          },
        ],
      )
      .rows
      .first
      .first
  end

  def run(directory)
    settings =
      YAML.safe_load_file("/tmp/member-review-project/merge.yml").merge(
        "source_url" => "https://source.example/",
        "upload_mode" => "preuploaded",
        "source_upload_root" => directory.to_s,
        "preupload_locations" => {
          "write" => "s3://fixture/incoming",
        },
      )
    directory.join("merge.yml").write(settings.to_yaml)
    config = Configuration.new(directory)
    raise unless config.data.fetch("source_url") == "https://source.example"
    inv = Inventory.new(config)
    target = { "bucket" => "fixture", "prefix" => "incoming", "read_prefixes" => {} }
    video_bytes = "fixture video"
    video_hash = Digest::SHA1.hexdigest(video_bytes)
    video = upload(directory, video_bytes, video_hash, "demo.mp4", "mp4")
    poster = Rails.public_path.join("images/avatar.png").binread
    poster_id = upload(directory, poster, "b" * 40, "#{video_hash}.png", "png")
    missing = upload(directory, "unavailable", "c" * 40, "lost.pdf", "pdf", present: false)
    recovered =
      upload(
        directory,
        "replacement",
        Digest::SHA1.hexdigest("replacement"),
        "found.png",
        "png",
        present: false,
      )
    replacements = directory.join("media-replacements/source")
    replacements.mkpath
    replacements.join("found.png").write("replacement")
    post =
      Post.find_by!(topic_id: Topic.find_by!(title: "Member review fixture").id, post_number: 1)
    [video, missing].each do |id|
      UploadReference.insert_all!([{ target_type: "Post", target_id: post.id, upload_id: id }])
    end
    review = MediaReview.new(config)
    approved = PreparedUploads::ApprovedOriginals.new(directory, target)
    inv.connect("source") do |pg|
      records =
        pg.exec_params(
          "SELECT * FROM uploads WHERE id=ANY($1::int[])",
          ["{#{[poster_id, missing, recovered].join(",")}}"],
        )
      review.inspect_local("source", records, approved)
    end
    raise "Replacement not recovered" unless review.files.values == [replacements.join("found.png")]
    review.export
    rows = JSON.parse(directory.join("media-review.json").read).fetch("rows")
    unless rows.any? { |r|
             r[2] == poster_id.to_s && r[3].end_with?("/#{post.topic_id}/1") &&
               r[4] == "Video poster (video bytes verified)"
           }
      raise "Wrong poster context"
    end
    bytes = directory.join("media-review.xlsx").binread
    Zip::File.open_buffer(bytes) do |zip|
      raise "Missing embedded preview" unless zip.any? { |e| e.name.start_with?("xl/media/") }
    end
    book = Workbook.parse(bytes)
    book[0]
      .sheet_data
      .rows
      .drop(1)
      .each { |row| row[0].change_contents(row[2].value == missing.to_s ? "Omit" : "Confirmed") }
    unless MediaReview.new(config).import(StringIO.new(book.stream.string)) == 2
      raise "Incorrect approval count"
    end
    manifest = PreparedUploads::ApprovedOriginals.new(directory, target)
    raise unless manifest.approved?("source", poster_id) && manifest.omissions.keys == [missing]
    plan = {
      "format_version" => 4,
      "topics" => [{ "source_topic_id" => post.topic_id, "action" => "copy_discussion" }],
      "categories" => [],
      "policy" => {
        "source_host" => "source.example",
        "destination_host" => "destination.example",
      },
    }
    post.update_columns(raw: "![missing](upload://placeholder) `upload://example`", cooked: "")
    revision =
      PostRevision
        .insert_all!(
          [
            {
              post_id: post.id,
              user_id: -1,
              number: 2,
              modifications: {
                "raw" => %w[upload://missing.png fixed],
              },
            },
          ],
        )
        .rows
        .first
        .first
    inventory = {
      "source" => {
        "uploads" => [],
        "optimized_images" => [],
      },
      "destination" => {
        "uploads" => [],
      },
    }
    inv.connect("source") do |pg|
      pg.exec("BEGIN")
      MediaReview.validate_omissions!(pg, manifest.omissions.values, config)
      ReferenceReview.new(plan, inventory).scan(pg)
    end
    unless plan.fetch("preserved_broken_post_uploads").pluck("url") == ["upload://placeholder"]
      raise "Wrong current exceptions"
    end
    historical =
      plan
        .fetch("preserved_broken_revision_uploads")
        .find { |row| row["source_revision_id"] == revision }
    raise "Wrong historical exceptions" unless historical.fetch("urls") == ["upload://missing.png"]
    changed = plan.except("preserved_broken_post_uploads", "preserved_broken_revision_uploads")
    post.update_column(:raw, post.raw + " ![another](upload://newmissing.png)")
    inv.connect("source") do |pg|
      pg.exec("BEGIN")
      ReferenceReview.new(changed, inventory).scan(pg)
    end
    urls = changed.fetch("preserved_broken_post_uploads").pluck("url")
    if changed == plan || urls.exclude?("upload://newmissing.png")
      raise "A new unresolved reference must invalidate the reviewed plan"
    end
    puts "Verified batch poster approval, replacement, omission, and current and historical reference review."
  end
end

Dir.mktmpdir { |dir| MediaReviewFixture.run(Pathname(dir)) }
