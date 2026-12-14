# frozen_string_literal: true

require "zip"

RSpec.describe "Request ingress and pre-decode hardening" do
  describe "Rack request envelope" do
    fab!(:user)
    fab!(:admin)

    it "returns 413 for GET requests with a body ahead of AnonymousCache" do
      body = '{"unexpected":true}'
      Middleware::AnonymousCache.any_instance.expects(:call).never

      get "/latest.json",
          headers: {
            "CONTENT_TYPE" => "application/json",
            "CONTENT_LENGTH" => body.bytesize.to_s,
            "rack.input" => StringIO.new(body),
          }

      expect(response.status).to eq(413)
      expect(response.headers["Cache-Control"]).to eq("private, max-age=0, must-revalidate")
    end

    it "returns 413 with an empty body for HEAD requests carrying a body ahead of AnonymousCache" do
      body = "unexpected"
      Middleware::AnonymousCache.any_instance.expects(:call).never

      head "/latest.json",
           headers: {
             "CONTENT_TYPE" => "text/plain",
             "CONTENT_LENGTH" => body.bytesize.to_s,
             "rack.input" => StringIO.new(body),
           }

      expect(response.status).to eq(413)
      expect(response.headers["Cache-Control"]).to eq("private, max-age=0, must-revalidate")
      expect(response.body).to eq("")
    end

    it "prioritizes 414 request target rejection ahead of 413 GET body rejection" do
      body = '{"unexpected":true}'

      get "/#{"a" * 4097}",
          headers: {
            "CONTENT_TYPE" => "application/json",
            "CONTENT_LENGTH" => body.bytesize.to_s,
            "rack.input" => StringIO.new(body),
          }

      expect(response.status).to eq(414)
      expect(response.headers["Cache-Control"]).to eq("private, max-age=0, must-revalidate")
    end

    it "returns 413 for ordinary JSON requests exceeding the default 2 MiB body limit" do
      sign_in(user)
      oversized_body = {
        draft_key: "new_topic",
        data: { reply: "a" * (2.megabytes + 1024) }.to_json,
        sequence: 0,
      }.to_json

      post "/drafts.json", params: oversized_body, headers: { "CONTENT_TYPE" => "application/json" }

      expect(response.status).to eq(413)
      expect(response.headers["Cache-Control"]).to eq("private, max-age=0, must-revalidate")
    end

    it "returns 413 for lengthless chunked JSON requests exceeding the 2 MiB body limit" do
      sign_in(user)
      oversized_body = {
        draft_key: "new_topic",
        data: { reply: "a" * (2.megabytes + 1024) }.to_json,
        sequence: 0,
      }.to_json

      post "/drafts.json",
           params: oversized_body,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "HTTP_TRANSFER_ENCODING" => "chunked",
             "CONTENT_LENGTH" => nil,
           }

      expect(response.status).to eq(413)
    end

    it "delivers the complete body downstream for accepted lengthless JSON requests with or without Transfer-Encoding" do
      sign_in(user)
      chunked_payload = { reply: "chunked body content" }.to_json
      chunked_body = { draft_key: "chunked_test_draft", data: chunked_payload, sequence: 0 }.to_json

      post "/drafts.json",
           params: chunked_body,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "HTTP_TRANSFER_ENCODING" => "chunked",
             "CONTENT_LENGTH" => nil,
           }

      expect(response.status).to eq(200)
      expect(Draft.get(user, "chunked_test_draft", 0)).to eq(chunked_payload)

      headerless_payload = { reply: "headerless lengthless content" }.to_json
      headerless_body = {
        draft_key: "headerless_test_draft",
        data: headerless_payload,
        sequence: 0,
      }.to_json

      post "/drafts.json",
           params: headerless_body,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "CONTENT_LENGTH" => nil,
           }

      expect(response.status).to eq(200)
      expect(Draft.get(user, "headerless_test_draft", 0)).to eq(headerless_payload)
    end

    it "does not bypass the 2 MiB body limit when multipart/form-data is sent to an ordinary route" do
      sign_in(user)
      boundary = "----DiscourseTestBoundary"
      multipart_body =
        "--#{boundary}\r\n" \
          "Content-Disposition: form-data; name=\"draft_key\"\r\n\r\n" \
          "new_topic\r\n" \
          "--#{boundary}\r\n" \
          "Content-Disposition: form-data; name=\"data\"\r\n\r\n" \
          "#{"a" * (2.megabytes + 1024)}\r\n" \
          "--#{boundary}--\r\n"

      post "/drafts.json",
           params: multipart_body,
           headers: {
             "CONTENT_TYPE" => "multipart/form-data; boundary=#{boundary}",
           }

      expect(response.status).to eq(413)
    end

    it "allows saving and reloading maximum-length Japanese and emoji URL-encoded drafts" do
      sign_in(user)

      [
        ["japanese_draft_test", "あ" * 149_000],
        ["emoji_draft_test", "😀" * 149_000],
      ].each do |draft_key, reply_text|
        draft_data = { reply: reply_text }.to_json
        form_body =
          URI.encode_www_form(draft_key: draft_key, sequence: 0, data: draft_data, owner: "owner_1")

        expect(form_body.bytesize).to be > 1.megabyte
        expect(draft_data.length).to be <= SiteSetting.max_draft_length

        post "/drafts.json",
             params: form_body,
             headers: {
               "CONTENT_TYPE" => "application/x-www-form-urlencoded",
             }

        expect(response.status).to eq(200)

        get "/drafts/#{draft_key}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["draft"]).to eq(draft_data)
      end
    end

    it "returns 413 for /srv/pv beacon requests exceeding 32 KiB even when sent as multipart" do
      oversized_beacon = { url: "/t/example/1", extra: "a" * (33 * 1024) }.to_json

      post "/srv/pv",
           params: oversized_beacon,
           headers: {
             "CONTENT_TYPE" => "multipart/form-data; boundary=----BeaconBoundary",
           }

      expect(response.status).to eq(413)
    end

    it "returns 413 for /srv/se engagement beacon requests exceeding 32 KiB" do
      oversized_beacon = { session_id: "abc", extra: "a" * (33 * 1024) }.to_json

      post "/srv/se", params: oversized_beacon, headers: { "CONTENT_TYPE" => "application/json" }

      expect(response.status).to eq(413)
    end

    it "allows valid beacon requests within 32 KiB" do
      post "/srv/pv",
           params: { url: "/latest" }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "HTTP_ORIGIN" => Discourse.base_url,
           }

      expect(response.status).to eq(204)

      post "/srv/se",
           params: { session_id: "abc" }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "HTTP_ORIGIN" => Discourse.base_url,
           }

      expect(response.status).to eq(204)
    end

    it "returns 414 for requests with an oversized path" do
      get "/#{"a" * 4097}"

      expect(response.status).to eq(414)
      expect(response.headers["Cache-Control"]).to eq("private, max-age=0, must-revalidate")
    end

    it "returns 414 for requests with excessive path separators" do
      get "/#{"a/" * 65}"

      expect(response.status).to eq(414)
    end

    it "returns 414 for requests with an oversized query string" do
      get "/latest.json?q=#{"a" * 33_000}"

      expect(response.status).to eq(414)
    end

    it "enforces beacon and path limits and preserves large-body exemptions under a relative URL root" do
      set_subfolder "/forum"
      oversized_beacon = { url: "/forum/latest", extra: "a" * (33 * 1024) }.to_json

      post "/srv/pv",
           params: oversized_beacon,
           headers: {
             "SCRIPT_NAME" => "/forum",
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(413)

      get "/#{"a" * 4095}", headers: { "SCRIPT_NAME" => "/forum" }

      expect(response.status).to eq(414)

      sign_in(admin)
      raw_email =
        "From: a@example.com\r\nTo: b@example.com\r\nSubject: Subfolder\r\n\r\n#{"x" * (2.megabytes + 1024)}"
      encoded_email = Base64.strict_encode64(raw_email)

      expect {
        post "/admin/email/handle_mail.json",
             params: { email_encoded: encoded_email }.to_json,
             headers: {
               "SCRIPT_NAME" => "/forum",
               "CONTENT_TYPE" => "application/json",
             }
      }.to change { Jobs::ProcessEmail.jobs.size }.by(1)

      expect(response.status).to eq(200)
    end

    it "allows ordinary routed JSON POST requests within limits" do
      sign_in(user)
      draft_data = { reply: "ordinary json post" }.to_json

      post "/drafts.json",
           params: { draft_key: "ordinary_json_test", sequence: 0, data: draft_data }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
      expect(Draft.get(user, "ordinary_json_test", 0)).to eq(draft_data)
    end

    it "enqueues inbound email exceeding 2 MiB via the supported email_encoded parameter" do
      sign_in(admin)
      raw_email =
        "From: a@example.com\r\nTo: b@example.com\r\nSubject: Hi\r\n\r\n#{"x" * (2.megabytes + 1024)}"
      encoded_email = Base64.strict_encode64(raw_email)

      expect {
        post "/admin/email/handle_mail.json",
             params: { email_encoded: encoded_email }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.to change { Jobs::ProcessEmail.jobs.size }.by(1)

      expect(response.status).to eq(200)
      expect(response.body).to include("queued for processing")
    end

    it "allows multipart uploads, backup chunks, theme imports, and badge CSVs exceeding 2 MiB and enforces max_large_request_body_bytes" do
      sign_in(admin)
      chunk_bytes = 2.megabytes + 1024
      large_tempfile = Tempfile.new(%w[large-upload .txt])
      large_tempfile.write("x" * chunk_bytes)
      large_tempfile.rewind
      uploaded_file =
        Rack::Test::UploadedFile.new(
          large_tempfile.path,
          "text/plain",
          false,
          original_filename: "large.txt",
        )

      SiteSetting.authorized_extensions = "txt"
      global_setting :max_large_request_body_bytes, 3.megabytes

      post "/uploads.json", params: { file: uploaded_file, type: "composer", synchronous: true }
      expect(response.status).to eq(200)
      expect(response.parsed_body["original_filename"]).to eq("large.txt")

      oversized_large_file = Tempfile.new(%w[too-large-upload .txt])
      oversized_large_file.write("x" * (3.megabytes + 2048))
      oversized_large_file.rewind
      oversized_upload =
        Rack::Test::UploadedFile.new(
          oversized_large_file.path,
          "text/plain",
          false,
          original_filename: "too-large.txt",
        )

      post "/uploads.json", params: { file: oversized_upload, type: "composer", synchronous: true }
      expect(response.status).to eq(413)

      backup_filename = "discourse-2026-01-01-000000-v20260101000000.tar.gz"
      backup_identifier = "req-limit-test-#{SecureRandom.hex(4)}"
      Admin::BackupsController.any_instance.stubs(:has_enough_space_on_disk?).returns(true)
      post "/admin/backups/upload",
           params: {
             resumableFilename: backup_filename,
             resumableIdentifier: backup_identifier,
             resumableChunkNumber: 1,
             resumableChunkSize: chunk_bytes,
             resumableCurrentChunkSize: chunk_bytes,
             resumableTotalSize: chunk_bytes * 2,
             file: uploaded_file,
           }
      expect(response.status).to eq(200)

      theme_zip = Tempfile.new(%w[large-theme .zip])
      Zip::OutputStream.open(theme_zip.path) do |stream|
        stream.put_next_entry("about.json")
        stream.write({ name: "Large Hardening Theme", about_url: nil, license_url: nil }.to_json)
        entry =
          Zip::Entry.new(
            theme_zip.path,
            "assets/padding.bin",
            compression_method: Zip::Entry::STORED,
          )
        stream.put_next_entry(entry)
        stream.write("x" * chunk_bytes)
      end
      expect(File.size(theme_zip.path)).to be > 2.megabytes
      theme_upload =
        Rack::Test::UploadedFile.new(
          theme_zip.path,
          "application/zip",
          true,
          original_filename: "large-theme.zip",
        )

      expect { post "/admin/themes/import.json", params: { theme: theme_upload } }.to change {
        Theme.count
      }.by(1)
      expect(response.status).to eq(201)

      badge = Fabricate(:badge)
      csv_file = Tempfile.new(%w[badge-award .csv])
      csv_line = "#{user.username},#{" " * 2048}\n"
      csv_file.write(csv_line * ((chunk_bytes / csv_line.bytesize) + 1))
      csv_file.rewind
      expect(File.size(csv_file.path)).to be > 2.megabytes
      csv_upload =
        Rack::Test::UploadedFile.new(
          csv_file.path,
          "text/csv",
          false,
          original_filename: "award.csv",
        )

      post "/admin/badges/award/#{badge.id}.json", params: { file: csv_upload }
      expect(response.status).to eq(200)
      expect(response.parsed_body["matched_users_count"]).to eq(1)
    ensure
      large_tempfile&.close!
      oversized_large_file&.close!
      theme_zip&.close!
      csv_file&.close!
      if backup_identifier
        FileUtils.rm_rf(
          File.join(BackupRestore::LocalBackupStore.base_directory, "tmp", backup_identifier),
        )
      end
    end

    it "allows MessageBus poll requests within limits" do
      post "/message-bus/test-client-id/poll",
           params: { "/latest" => -1 }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
    end
  end

  describe "Global parameter structure limits" do
    fab!(:user)
    fab!(:admin)

    let(:valid_draft_fields) do
      {
        draft_key: "struct_limit_test",
        sequence: 0,
        data: { reply: "valid draft payload" }.to_json,
      }
    end

    before { sign_in(user) }

    it "returns 400 for otherwise valid JSON bodies exceeding maximum nesting depth" do
      deep_nested = 35.times.reduce(1) { |acc, _| { a: acc } }
      deep_json = valid_draft_fields.merge(nested: deep_nested).to_json

      post "/drafts.json", params: deep_json, headers: { "CONTENT_TYPE" => "application/json" }

      expect(response.status).to eq(400)
    end

    it "returns 400 for otherwise valid JSON bodies containing an array exceeding 1,000 elements" do
      oversized_array = valid_draft_fields.merge(ids: (1..1001).to_a).to_json

      post "/drafts.json",
           params: oversized_array,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(400)
    end

    it "returns 400 for otherwise valid JSON bodies exceeding 4,000 total collection nodes" do
      nested_arrays = valid_draft_fields.merge(groups: Array.new(10) { Array.new(450, 1) }).to_json

      post "/drafts.json", params: nested_arrays, headers: { "CONTENT_TYPE" => "application/json" }

      expect(response.status).to eq(400)
    end

    it "returns 400 for JSON, form, multipart, query, and cross-source multiparameter key floods" do
      json_multiparam =
        valid_draft_fields.merge(
          (1..25).each_with_object({}) { |index, hash| hash["field(#{index}i)"] = "1" },
        )
      post "/drafts.json",
           params: json_multiparam.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }
      expect(response.status).to eq(400)

      form_multiparam =
        URI.encode_www_form(
          valid_draft_fields.to_a + (1..25).map { |index| ["field(#{index}f)", "1"] },
        )
      post "/drafts.json",
           params: form_multiparam,
           headers: {
             "CONTENT_TYPE" => "application/x-www-form-urlencoded",
           }
      expect(response.status).to eq(400)

      boundary = "----MultipartParamLimit"
      multipart_fields = valid_draft_fields.to_a + (1..25).map { |index| ["field(#{index}i)", "1"] }
      multipart_body =
        multipart_fields
          .map do |name, value|
            "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n"
          end
          .join + "--#{boundary}--\r\n"
      post "/drafts.json",
           params: multipart_body,
           headers: {
             "CONTENT_TYPE" => "multipart/form-data; boundary=#{boundary}",
           }
      expect(response.status).to eq(400)

      query_multiparam = (1..25).map { |index| "field(#{index})=1" }.join("&")
      get "/latest.json?#{query_multiparam}"
      expect(response.status).to eq(400)

      query_half = (1..11).map { |index| "q(#{index}i)=1" }.join("&")
      body_half =
        valid_draft_fields.merge(
          (1..11).each_with_object({}) { |index, hash| hash["b(#{index}i)"] = "1" },
        )
      post "/drafts.json?#{query_half}",
           params: body_half.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }
      expect(response.status).to eq(400)
    end

    it "returns 400 for deeply nested URL-encoded form, multipart form, and query parameters" do
      deep_key = "a#{"[b]" * 35}"

      post "/drafts.json",
           params: "#{URI.encode_www_form(valid_draft_fields)}&#{deep_key}=1",
           headers: {
             "CONTENT_TYPE" => "application/x-www-form-urlencoded",
           }
      expect(response.status).to eq(400)

      boundary = "----MultipartDepthLimit"
      multipart_fields = valid_draft_fields.to_a + [[deep_key, "1"]]
      multipart_body =
        multipart_fields
          .map do |name, value|
            "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n"
          end
          .join + "--#{boundary}--\r\n"
      post "/drafts.json",
           params: multipart_body,
           headers: {
             "CONTENT_TYPE" => "multipart/form-data; boundary=#{boundary}",
           }
      expect(response.status).to eq(400)

      get "/latest.json?#{deep_key}=1"
      expect(response.status).to eq(400)
    end

    it "allows S3 multipart upload and backup completion with 10,000 parts" do
      setup_s3
      SiteSetting.enable_direct_s3_uploads = true
      SiteSetting.enable_backups = true
      SiteSetting.s3_backup_bucket = "s3-backup-bucket"
      SiteSetting.backup_location = BackupLocationSiteSetting::S3
      sign_in(admin)

      parts = (1..10_000).map { |n| { part_number: n, etag: "\"etag-#{n}\"" } }

      upload_store = FileStore::S3Store.new
      upload_stub =
        Fabricate(
          :external_upload_stub,
          created_by: admin,
          multipart: true,
          key: upload_store.temporary_upload_path("archive.zip"),
          original_filename: "archive.zip",
        )
      completed_upload = Fabricate(:upload, user: admin)
      upload_store.expects(:complete_multipart).with { |args| args[:parts].length == 10_000 }

      UploadsController.any_instance.stubs(:check_multipart_upload_exists).returns(nil)
      ExternalUploadManager.stubs(:store_for_upload_type).returns(upload_store)
      ExternalUploadManager.any_instance.expects(:transform!).returns(completed_upload)

      post "/uploads/complete-multipart.json",
           params: { unique_identifier: upload_stub.unique_identifier, parts: parts }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["id"]).to eq(completed_upload.id)

      backup_store = BackupRestore::S3BackupStore.new
      backup_stub =
        Fabricate(
          :external_upload_stub,
          created_by: admin,
          multipart: true,
          upload_type: "backup",
          key: backup_store.temporary_upload_path("backup.tar.gz"),
          original_filename: "backup.tar.gz",
        )
      backup_store.expects(:complete_multipart).with { |args| args[:parts].length == 10_000 }
      fake_backup_result = Struct.new(:errors).new([])

      Admin::BackupsController.any_instance.stubs(:check_multipart_upload_exists).returns(nil)
      ExternalUploadManager.stubs(:store_for_upload_type).returns(backup_store)
      ExternalUploadManager.any_instance.expects(:transform!).returns(fake_backup_result)

      post "/admin/backups/complete-multipart.json",
           params: { unique_identifier: backup_stub.unique_identifier, parts: parts }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
    end

    it "preserves browser form-encoded category search and bulk post moderation with more than 1,000 IDs" do
      sign_in(admin)
      category1 = Fabricate(:category)
      category2 = Fabricate(:category)
      select_ids = (100_000..101_050).to_a + [category1.id, category2.id]
      category_search_form =
        URI.encode_www_form(
          [["term", ""], ["reject_category_ids[]", category2.id.to_s]] +
            select_ids.map { |id| ["select_category_ids[]", id.to_s] },
        )

      post "/categories/search.json",
           params: category_search_form,
           headers: {
             "CONTENT_TYPE" => "application/x-www-form-urlencoded",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq([category1.id])

      topic = Fabricate(:topic)
      post1 = Fabricate(:post, topic: topic)
      post2 = Fabricate(:post, topic: topic)
      post3 = Fabricate(:post, topic: topic)
      move_ids = [post2.id] + (1_000_000..1_001_049).to_a + [post3.id]
      move_form =
        URI.encode_www_form(
          [["title", "Moved posts target topic title"]] +
            move_ids.map { |id| ["post_ids[]", id.to_s] },
        )

      post "/t/#{topic.id}/move-posts.json",
           params: move_form,
           headers: {
             "CONTENT_TYPE" => "application/x-www-form-urlencoded",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(post1.reload.topic_id).to eq(topic.id)
      expect(post2.reload.topic_id).not_to eq(topic.id)
      expect(post3.reload.topic_id).to eq(post2.topic_id)

      new_owner = Fabricate(:user)
      owner_ids = (2_000_000..2_001_050).to_a + [post1.id]
      change_owner_form =
        URI.encode_www_form(
          [["username", new_owner.username]] + owner_ids.map { |id| ["post_ids[]", id.to_s] },
        )

      post "/t/#{topic.id}/change-owner.json",
           params: change_owner_form,
           headers: {
             "CONTENT_TYPE" => "application/x-www-form-urlencoded",
           }

      expect(response.status).to eq(200)
      expect(post1.reload.user_id).to eq(new_owner.id)

      merge_author = Fabricate(:user)
      merge_topic = Fabricate(:topic, user: merge_author)
      Fabricate(:post, topic: merge_topic, user: merge_author, raw: "Opening post body")
      merge_post1 =
        Fabricate(:post, topic: merge_topic, user: merge_author, raw: "First merge body")
      merge_post2 =
        Fabricate(:post, topic: merge_topic, user: merge_author, raw: "Second merge body")
      merge_ids = (3_000_000..3_001_050).to_a + [merge_post1.id, merge_post2.id]
      merge_form = URI.encode_www_form(merge_ids.map { |id| ["post_ids[]", id.to_s] })

      put "/posts/merge_posts.json",
          params: merge_form,
          headers: {
            "CONTENT_TYPE" => "application/x-www-form-urlencoded",
          }

      expect(response.status).to eq(200)
      expect(merge_post2.reload.raw).to include("First merge body")
      expect(merge_post2.raw).to include("Second merge body")
      expect(Post.find_by(id: merge_post1.id)).to be_nil
    end
  end

  describe "Route recognition and URL helper boundaries" do
    fab!(:admin)

    it "rejects oversized paths and excessive separators even when matching a wildcard route" do
      expect(Rails.application.routes.recognize_path("/category/valid-slug")).to include(
        controller: "categories",
        action: "redirect",
      )

      expect {
        Rails.application.routes.recognize_path("/category/#{"a" * 10_501}")
      }.to raise_error(ActionController::RoutingError)

      expect { Rails.application.routes.recognize_path("/category/#{"a/" * 65}") }.to raise_error(
        ActionController::RoutingError,
      )

      expect(Discourse.route_for("/category/#{"a" * 10_501}")).to be_nil
    end

    it "returns nil when raise_on_missing is false and preserves mounted engine delegation and parent fallback" do
      oversized_wildcard = "/category/#{"a" * 10_501}"
      req = ActionDispatch::Request.new(Rack::MockRequest.env_for(oversized_wildcard))
      result =
        Rails.application.routes.recognize_path_with_request(
          req,
          oversized_wildcard,
          {},
          raise_on_missing: false,
        )

      expect(result).to be_nil

      mounted_engine = Class.new(Rails::Engine)
      mounted_engine.routes.draw { get "/engine-ping" => "list#latest" }

      parent_routes = ActionDispatch::Routing::RouteSet.new
      parent_routes.draw do
        mount mounted_engine, at: "/", as: :test_mounted_engine
        get "/parent-fallback" => "list#latest"
      end

      expect(parent_routes.recognize_path("/engine-ping")).to include(
        controller: "list",
        action: "latest",
      )
      expect(parent_routes.recognize_path("/parent-fallback")).to include(
        controller: "list",
        action: "latest",
      )
    end

    it "enforces MAX_URL_LENGTH in UrlHelper, UrlValidator, and admin Permalink creation without 500s" do
      oversized_ascii = "https://example.com/#{"a" * (UrlHelper::MAX_URL_LENGTH + 1)}"
      oversized_unicode = "https://example.com/é#{"a" * UrlHelper::MAX_URL_LENGTH}"

      expect { UrlHelper.encode(oversized_ascii) }.to raise_error(Addressable::URI::InvalidURIError)
      expect { UrlHelper.encode_and_parse(oversized_ascii) }.to raise_error(
        Addressable::URI::InvalidURIError,
      )
      expect(UrlHelper.relaxed_parse(oversized_ascii)).to be_nil
      expect(UrlHelper.rails_route_from_url(oversized_ascii)).to be_nil

      record_class =
        Class.new do
          include ActiveModel::Validations
          attr_accessor :website
          validates :website, url: true
        end

      [oversized_ascii, oversized_unicode].each do |url|
        record = record_class.new
        record.website = url
        expect(record.valid?).to eq(false)
      end

      sign_in(admin)
      post "/admin/permalinks.json",
           params: {
             permalink: {
               url: "old/#{"a" * (UrlHelper::MAX_URL_LENGTH + 1)}",
               permalink_type: "external_url",
               permalink_type_value: "https://example.com/target",
             },
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to be_present
    end
  end

  describe "Pre-decode parser boundaries" do
    describe "RSA public key parsing" do
      it "rejects oversized or private-key PEMs during login redirect" do
        SiteSetting.login_required = true

        get "/latest",
            params: {
              user_api_public_key:
                "-----BEGIN PUBLIC KEY-----\n#{"A" * 5000}\n-----END PUBLIC KEY-----",
              auth_redirect: "discourse://auth_redirect",
            }

        expect(response.status).to eq(200)
        expect(response.body).to eq(I18n.t("user_api_key.invalid_public_key"))

        private_key = OpenSSL::PKey::RSA.new(2048).to_pem
        get "/latest",
            params: {
              user_api_public_key: private_key,
              auth_redirect: "discourse://auth_redirect",
            }

        expect(response.status).to eq(200)
        expect(response.body).to eq(I18n.t("user_api_key.invalid_public_key"))
      end

      it "accepts a valid 2048-bit RSA public key during login redirect and stored-key device auth" do
        SiteSetting.login_required = true
        SiteSetting.allow_user_api_key_scopes = "one_time_password|read"
        public_key = OpenSSL::PKey::RSA.new(2048).public_key.to_pem

        get "/latest",
            params: {
              user_api_public_key: public_key,
              auth_redirect: "discourse://auth_redirect",
            }

        expect(response.status).to eq(302)
        expect(response.headers["Location"]).to eq("discourse://auth_redirect?otp=true")

        SiteSetting.login_required = false
        client =
          UserApiKeyClient.create!(
            client_id: SecureRandom.hex(16),
            application_name: "Stored Key Client",
            public_key: public_key,
          )

        post "/user-api-key/device.json",
             params: {
               client_id: client.client_id,
               scopes: "read",
               nonce: SecureRandom.hex(16),
               padding: "oaep",
             },
             as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["device_code"]).to be_present
      end
    end

    describe "WebAuthn attestation decoding" do
      include DiscourseWebauthnIntegrationHelpers

      fab!(:user)

      before do
        simulate_localhost_webauthn_challenge
        DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
        UsersController.any_instance.stubs(:server_session_confirmed?).returns(true)
      end

      it "rejects oversized CBOR attestations before CBOR.decode runs and creates no key" do
        sign_in(user)
        post "/u/create_second_factor_security_key.json"
        expect(response.status).to eq(200)

        oversized_valid_cbor = Base64.strict_encode64(CBOR.encode("a" * 5000))
        CBOR.expects(:decode).never

        post "/u/register_second_factor_security_key.json",
             params: valid_security_key_create_post_data.merge(attestation: oversized_valid_cbor)

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("webauthn.validation.malformed_attestation_error"),
        )
        expect(user.security_keys.count).to eq(0)
      end

      it "allows valid security key registration" do
        sign_in(user)
        post "/u/create_second_factor_security_key.json"
        expect(response.status).to eq(200)

        post "/u/register_second_factor_security_key.json",
             params: valid_security_key_create_post_data

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(user.security_keys.count).to eq(1)
      end
    end

    describe "Username availability and signup checks" do
      it "preserves NFD-decomposed Unicode usernames at availability and signup while rejecting oversized inputs before route recognition" do
        SiteSetting.unicode_usernames = true
        SiteSetting.max_username_length = 40
        nfd_korean = ("각" * 40).unicode_normalize(:nfd)

        get "/u/check_username.json", params: { username: nfd_korean }

        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(true)

        get "/session/hp.json"
        hp = response.parsed_body

        post "/u.json",
             params: {
               name: "Korean User",
               email: "nfd-korean@example.com",
               password: "supersecretpassword123",
               password_confirmation: hp["value"],
               challenge: hp["challenge"].reverse,
               username: nfd_korean,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(true)
        expect(User.find_by_username(nfd_korean.unicode_normalize)).to be_present

        Rails.application.routes.expects(:recognize_path).never
        get "/u/check_username.json", params: { username: "a" * 1000 }

        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(false)
        expect(response.parsed_body["errors"]).to be_present

        get "/session/hp.json"
        hp2 = response.parsed_body

        post "/u.json",
             params: {
               name: "Test User",
               email: "oversized-username@example.com",
               password: "supersecretpassword123",
               password_confirmation: hp2["value"],
               challenge: hp2["challenge"].reverse,
               username: "😀" * 170,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
      end
    end

    describe "Mandrill webhook verification" do
      before { SiteSetting.mandrill_authentication_key = "secret_key" }

      it "rejects non-string and multiparameter-spoofed mandrill_events payloads with 406" do
        post "/webhooks/mandrill",
             params: { mandrill_events: 12_345 }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
               "X-Mandrill-Signature" => "non-blank-signature",
             }

        expect(response.status).to eq(406)

        spoofed_payload = "#{Discourse.base_url}/webhooks/mandrillmandrill_events(1i)[]"
        spoofed_signature =
          Base64.strict_encode64(
            OpenSSL::HMAC.digest("sha1", SiteSetting.mandrill_authentication_key, spoofed_payload),
          )

        post "/webhooks/mandrill",
             params: {
               "mandrill_events(1i)" => "[]",
             },
             headers: {
               "X-Mandrill-Signature" => spoofed_signature,
             }

        expect(response.status).to eq(406)
      end

      it "accepts a valid signed Mandrill webhook payload" do
        events_json = "[]"
        payload = "#{Discourse.base_url}/webhooks/mandrillmandrill_events#{events_json}"
        signature =
          Base64.strict_encode64(
            OpenSSL::HMAC.digest("sha1", SiteSetting.mandrill_authentication_key, payload),
          )

        post "/webhooks/mandrill",
             params: {
               mandrill_events: events_json,
             },
             headers: {
               "X-Mandrill-Signature" => signature,
             }

        expect(response.status).to eq(200)
      end
    end

    describe "Reviewables additional filters" do
      fab!(:admin)
      fab!(:reviewable1, :reviewable_queued_post)
      fab!(:reviewable2, :reviewable_queued_post)

      it "applies registered custom filters without interning unknown JSON keys into Ruby symbols" do
        sign_in(admin)
        unknown_key = "unregistered_filter_#{SecureRandom.hex(8)}"
        custom_filter = [:only_target_id, ->(results, value) { results.where(id: value.to_i) }]
        Reviewable.add_custom_filter(custom_filter)

        get "/review.json",
            params: {
              additional_filters: {
                :only_target_id => reviewable1.id.to_s,
                unknown_key => "ignored",
              }.to_json,
            }

        expect(response.status).to eq(200)
        returned_ids = response.parsed_body["reviewables"].map { |r| r["id"] }
        expect(returned_ids).to eq([reviewable1.id])
        expect(Symbol.all_symbols.map(&:to_s)).not_to include(unknown_key)
      ensure
        Reviewable.custom_filters.delete(custom_filter)
      end
    end

    describe "Upload filename and Content-Disposition bounds" do
      let(:long_filenames) { ["#{"a" * 3000}.txt", "#{"😀" * 500}.txt", "a.#{"b" * 2000}"] }

      it "returns a Content-Disposition header <= 1,600 bytes for long ASCII, multibyte, and oversized-extension local downloads" do
        SiteSetting.authorized_extensions = "*"
        long_filenames.each do |filename|
          upload = Fabricate(:upload, original_filename: filename, extension: "txt")
          file_path = Discourse.store.path_for(upload)
          FileUtils.mkdir_p(File.dirname(file_path))
          File.write(file_path, "hello")

          get "/uploads/short-url/#{upload.base62_sha1}.txt"

          expect(response.status).to eq(200)
          expect(response.headers["Content-Disposition"].bytesize).to be <= 1600
        ensure
          FileUtils.rm_f(file_path) if file_path
        end
      end

      it "bounds Content-Disposition headers <= 1,600 bytes on S3 formatting and presigned URLs across all filename shapes" do
        setup_s3
        s3_store = FileStore::S3Store.new

        long_filenames.each do |filename|
          header = FileStore::S3Store.content_disposition_for(filename, disposition: "attachment")
          expect(header.bytesize).to be <= 1600
          expect(header).to start_with("attachment;")

          s3_object = mock("s3_object")
          s3_store.stubs(:object_from_path).returns(s3_object)
          s3_object
            .expects(:presigned_url)
            .with do |method, opts|
              method == :get && opts[:response_content_disposition].bytesize <= 1600
            end
            .returns("https://s3.example.com/signed")

          s3_store.send(
            :presigned_get_url,
            "/original/1X/abc.txt",
            force_download: true,
            filename: filename,
          )
        end
      end
    end
  end
end

RSpec.describe "Request ingress hardening on multisite", type: %i[multisite request] do
  it "enforces ingress limits ahead of multisite selection" do
    test_multisite_connection("second") do
      host! "test2.localhost"

      TestMultisiteMiddleware.any_instance.expects(:call).never
      get "/#{"a" * 4097}"
      expect(response.status).to eq(414)
    end
  end

  it "preserves valid requests on a secondary multisite database" do
    test_multisite_connection("second") do
      user = Fabricate(:user)

      host! "test.localhost"
      get "/u/#{user.username}.json"
      expect(response.status).to eq(404)

      host! "test2.localhost"
      get "/u/#{user.username}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["user"]["username"]).to eq(user.username)
    end
  end
end
