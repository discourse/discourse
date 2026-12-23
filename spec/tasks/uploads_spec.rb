# frozen_string_literal: true

RSpec.describe "tasks/uploads" do
  before do
    SiteSetting.authorized_extensions += "|pdf"
    STDIN.stubs(:gets).returns("y\n")
  end

  describe "uploads:secure_upload_analyse_and_update" do
    fab!(:post_1, :post)
    fab!(:post_2, :post)
    fab!(:post_3, :post)

    let!(:uploads) { [multi_post_upload_1, upload_1, upload_2, upload_3] }
    let(:multi_post_upload_1) { Fabricate(:upload_s3) }
    let(:upload_1) { Fabricate(:upload_s3) }
    let(:upload_2) { Fabricate(:upload_s3) }
    let(:upload_3) { Fabricate(:upload_s3, original_filename: "test.pdf", extension: "pdf") }

    before do
      UploadReference.create(target: post_1, upload: multi_post_upload_1)
      UploadReference.create(target: post_2, upload: multi_post_upload_1)
      UploadReference.create(target: post_2, upload: upload_1)
      UploadReference.create(target: post_3, upload: upload_2)
      UploadReference.create(target: post_3, upload: upload_3)
    end

    def invoke_task
      capture_stdout { invoke_rake_task("uploads:secure_upload_analyse_and_update") }
    end

    context "when the store is internal" do
      it "does nothing; this is for external store only" do
        Upload.expects(:transaction).never
        expect { invoke_task }.to raise_error(SystemExit)
      end
    end

    context "when store is external" do
      before do
        setup_s3
        uploads.each { |upload| stub_upload(upload) }
      end

      context "when secure upload is enabled" do
        before { SiteSetting.secure_uploads = true }

        after do
          if File.exist?("secure_upload_analyse_and_update_posts_for_rebake.json")
            File.delete("secure_upload_analyse_and_update_posts_for_rebake.json")
          end
        end

        it "sets an access_control_post for each post upload, using the first linked post in the case of multiple links" do
          invoke_task
          expect(multi_post_upload_1.reload.access_control_post).to eq(post_1)
          expect(upload_1.reload.access_control_post).to eq(post_2)
          expect(upload_2.reload.access_control_post).to eq(post_3)
          expect(upload_3.reload.access_control_post).to eq(post_3)
        end

        context "when login_required" do
          before { SiteSetting.login_required = true }

          it "sets everything attached to a post as secure" do
            invoke_task

            expect(upload_2.reload.secure).to eq(true)
            expect(upload_1.reload.secure).to eq(true)
            expect(upload_3.reload.secure).to eq(true)
          end

          it "writes a file with the post IDs to rebake" do
            invoke_task

            expect(File.exist?("secure_upload_analyse_and_update_posts_for_rebake.json")).to eq(
              true,
            )
            expect(
              JSON.parse(File.read("secure_upload_analyse_and_update_posts_for_rebake.json")),
            ).to eq({ "post_ids" => [post_1.id, post_2.id, post_3.id] })
          end

          it "sets the baked_version to NULL for affected posts" do
            invoke_task

            expect(post_1.reload.baked_version).to eq(nil)
            expect(post_2.reload.baked_version).to eq(nil)
            expect(post_3.reload.baked_version).to eq(nil)
          end

          context "when secure_uploads_pm_only" do
            before { SiteSetting.secure_uploads_pm_only = true }

            it "only sets everything attached to a private message post as secure and rebakes all those posts" do
              post_3.topic.update(archetype: "private_message", category: nil)

              invoke_task

              expect(post_1.reload.baked_version).not_to eq(nil)
              expect(post_2.reload.baked_version).not_to eq(nil)
              expect(post_3.reload.baked_version).to eq(nil)
              expect(upload_1.reload.secure).to eq(false)
              expect(upload_2.reload.secure).to eq(true)
              expect(upload_3.reload.secure).to eq(true)
            end
          end
        end

        context "when secure_uploads_pm_only" do
          before { SiteSetting.secure_uploads_pm_only = true }

          it "sets a non-PM post upload to not secure" do
            upload_2.update!(secure: true)
            invoke_task
            expect(upload_2.reload.secure).to eq(false)
          end

          it "sets a read restricted category upload to not secure and rebakes its post" do
            post_3.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
            upload_2.update!(secure: true)
            invoke_task
            expect(upload_2.reload.secure).to eq(false)
            expect(post_3.reload.baked_version).to eq(nil)
          end
        end

        it "sets the uploads that are media and attachments in the read restricted topic category to secure" do
          post_3.topic.update(category: Fabricate(:private_category, group: Fabricate(:group)))
          invoke_task
          expect(upload_2.reload.secure).to eq(true)
          expect(upload_1.reload.secure).to eq(false)
          expect(upload_3.reload.secure).to eq(true)
        end

        it "sets the upload in the PM topic to secure" do
          post_3.topic.update(archetype: "private_message", category: nil)
          invoke_task
          expect(upload_2.reload.secure).to eq(true)
          expect(upload_1.reload.secure).to eq(false)
        end

        it "sets the baked_version version to NULL for the posts attached for uploads that change secure status" do
          post_3.topic.update(category: Fabricate(:private_category, group: Fabricate(:group)))

          invoke_task

          expect(post_1.reload.baked_version).not_to eq(nil)
          expect(post_2.reload.baked_version).not_to eq(nil)
          expect(post_3.reload.baked_version).to eq(nil)
        end

        context "for an upload that is already secure and does not need to change" do
          before do
            post_3.topic.update(archetype: "private_message", category: nil)
            upload_2.update(access_control_post: post_3)
            upload_2.update_secure_status
            upload_3.update(access_control_post: post_3)
            upload_3.update_secure_status
          end

          it "does not rebake the associated post" do
            freeze_time

            post_3.update_columns(baked_at: 1.week.ago)
            invoke_task

            expect(post_3.reload.baked_at).to eq_time(1.week.ago)
          end

          it "does not attempt to update the acl" do
            FileStore::S3Store
              .any_instance
              .expects(:update_upload_access_control)
              .with(upload_2)
              .never
            invoke_task
          end
        end

        context "for an upload that is already secure and is changing to not secure" do
          it "changes the upload to not secure and updates the ACL" do
            upload_to_mark_not_secure = Fabricate(:upload_s3, secure: true)
            post_for_upload = Fabricate(:post)
            UploadReference.create(target: post_for_upload, upload: upload_to_mark_not_secure)

            setup_s3
            uploads.each { |upload| stub_upload(upload) }
            stub_upload(upload_to_mark_not_secure)

            invoke_task
            expect(upload_to_mark_not_secure.reload.secure).to eq(false)
          end
        end

        context "when another upload changes security in the same run" do
          before { upload_1.update!(secure: true) }

          it "leaves secure private message and read restricted category uploads unchanged" do
            pm_upload = Fabricate(:upload_s3, secure: true)
            UploadReference.create!(target: Fabricate(:private_message_post), upload: pm_upload)
            post_3.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
            [upload_2, upload_3].each { |upload| upload.update!(secure: true) }

            invoke_task

            expect(Upload.where(secure: true)).to contain_exactly(pm_upload, upload_2, upload_3)
            expect(
              Jobs::SyncAccessControlForUploads.jobs.last["args"][0]["upload_ids"],
            ).to contain_exactly(upload_1.id)
            expect(post_3.reload.baked_version).not_to eq(nil)
          end

          it "keeps a secure upload without a post secure" do
            draft_upload = Fabricate(:upload_s3, secure: true)
            UploadReference.create!(target: Fabricate(:draft), upload: draft_upload)

            invoke_task

            expect(draft_upload.reload.secure).to eq(true)
          end
        end

        it "keeps a secure upload secure when its post no longer exists" do
          upload_2.update!(secure: true)
          Post.where(id: post_3.id).delete_all

          invoke_task

          expect(upload_2.reload.secure).to eq(true)
        end

        it "keeps a deleted topic's upload secure when its read restricted category is deleted" do
          category = Fabricate(:private_category, group: Fabricate(:group))
          post_3.topic.update!(category: category)
          upload_2.update!(secure: true)
          post_3.topic.trash!
          category.destroy!

          invoke_task

          expect(upload_2.reload.secure).to eq(true)
        end

        it "matches the access control of an optimized video to its original and rebakes the post" do
          SiteSetting.authorized_extensions += "|mp4"
          post_3.topic.update!(archetype: "private_message", category: nil)
          public_video = Fabricate(:optimized_video, upload: upload_1)
          private_video = Fabricate(:optimized_video, upload: upload_2)
          [upload_2, upload_3].each { |upload| upload.update!(secure: true) }
          public_video.optimized_upload.update!(secure: true)

          invoke_task

          expect(public_video.optimized_upload.reload.secure).to eq(false)
          expect(private_video.optimized_upload.reload).to have_attributes(
            secure: true,
            access_control_post: post_3,
          )
          expect(Jobs::SyncAccessControlForUploads.jobs.last["args"][0]["upload_ids"]).to include(
            public_video.optimized_upload_id,
            private_video.optimized_upload_id,
          )
          expect([post_2, post_3].map { |post| post.reload.baked_version }).to eq([nil, nil])
        end
      end
    end
  end

  describe "uploads:disable_secure_uploads" do
    def invoke_task
      capture_stdout { invoke_rake_task("uploads:disable_secure_uploads") }
    end

    before do
      setup_s3
      uploads.each { |upload| stub_upload(upload) }

      SiteSetting.secure_uploads = true
      UploadReference.create(target: post_1, upload: upload_1)
      UploadReference.create(target: post_1, upload: upload_2)
      UploadReference.create(target: post_2, upload: upload_3)
      UploadReference.create(target: post_2, upload: upload_4)
      UploadReference.create(target: draft, upload: upload_6)
    end

    after do
      if File.exist?("secure_upload_analyse_and_update_posts_for_rebake.json")
        File.delete("secure_upload_analyse_and_update_posts_for_rebake.json")
      end
    end

    fab!(:post_1, :post)
    fab!(:post_2, :post)

    let!(:uploads) { [upload_1, upload_2, upload_3, upload_4, upload_5] }
    let(:draft) { Fabricate(:draft) }
    let(:upload_1) { Fabricate(:upload_s3, secure: true, access_control_post: post_1) }
    let(:upload_2) { Fabricate(:upload_s3, secure: true, access_control_post: post_1) }
    let(:upload_3) { Fabricate(:upload_s3, secure: true, access_control_post: post_2) }
    let(:upload_4) { Fabricate(:upload_s3, secure: true, access_control_post: post_2) }
    let(:upload_5) { Fabricate(:upload_s3, secure: false) }
    let(:upload_6) { Fabricate(:upload_s3, secure: true) }

    it "disables the secure upload setting" do
      invoke_task
      expect(SiteSetting.secure_uploads).to eq(false)
    end

    it "updates all secure uploads to secure: false" do
      invoke_task
      [upload_1, upload_2, upload_3, upload_4, upload_6].each do |upl|
        expect(upl.reload.secure).to eq(false)
      end
    end

    it "sets the baked_version to NULL for affected posts" do
      invoke_task

      expect(post_1.reload.baked_version).to eq(nil)
      expect(post_2.reload.baked_version).to eq(nil)
    end

    it "writes a file with the post IDs to rebake" do
      invoke_task

      expect(File.exist?("secure_upload_analyse_and_update_posts_for_rebake.json")).to eq(true)
      expect(JSON.parse(File.read("secure_upload_analyse_and_update_posts_for_rebake.json"))).to eq(
        { "post_ids" => [post_1.id, post_2.id] },
      )
    end

    it "updates the affected ACLs via the SyncAccessControlForUploads job" do
      invoke_task
      expect(Jobs::SyncAccessControlForUploads.jobs.last["args"][0]["upload_ids"]).to match_array(
        [upload_1.id, upload_2.id, upload_3.id, upload_4.id, upload_6.id],
      )
    end
  end

  describe "uploads:gather" do
    let(:public_dir) { Dir.mktmpdir }

    before { Rails.stubs(:public_path).returns(Pathname.new(public_dir)) }
    after { FileUtils.rm_rf(public_dir) }

    it "moves uploads from other site folders" do
      upload = Fabricate(:upload, url: "/uploads/other/original/1X/it's.png")
      FileUtils.mkdir_p(File.join(public_dir, "uploads/other/original/1X"))
      File.write(File.join(public_dir, upload.url), "a")
      post = Fabricate(:post, raw: "[upload](#{upload.url})")
      expect(post.cooked).to include(upload.url)

      capture_stdout { invoke_rake_task("uploads:gather") }

      expect(upload.reload.url).to eq("/uploads/default/original/1X/it's.png")
      expect(File.read(File.join(public_dir, upload.url))).to eq("a")
      expect(post.reload.raw).to include(upload.url)
      expect(post.cooked).to include(upload.url)
    end

    it "skips a URL that names the destination directory instead of a file" do
      upload = Fabricate(:upload, url: "/uploads/other/")
      destination = File.join(public_dir, "uploads/default")
      FileUtils.mkdir_p(destination)
      File.write(File.join(destination, "existing.png"), "a")

      output = capture_stdout { invoke_rake_task("uploads:gather") }

      expect(output).to include("!")
      expect(upload.reload.url).to eq("/uploads/other/")
    end

    it "does not link or remap an empty source file" do
      url = "/uploads/other/original/empty.png"
      upload = Fabricate(:upload, url: url)
      source = File.join(public_dir, url)
      destination = File.join(public_dir, "uploads/default/original/empty.png")
      FileUtils.mkdir_p(File.dirname(source))
      FileUtils.touch(source)

      output = capture_stdout { invoke_rake_task("uploads:gather") }

      expect(output).to include("!")
      expect(upload.reload.url).to eq(url)
      expect(File.exist?(destination)).to eq(false)
    end

    it "does not remap when the destination is an existing nested directory" do
      url = "/uploads/other/original/upload.png"
      upload = Fabricate(:upload, url: url)
      source = File.join(public_dir, url)
      destination = File.join(public_dir, "uploads/default/original/upload.png")
      FileUtils.mkdir_p([File.dirname(source), destination])
      File.write(source, "a")

      output = capture_stdout { invoke_rake_task("uploads:gather") }

      expect(output).to include("!")
      expect(upload.reload.url).to eq(url)
      expect(Dir.children(destination)).to be_empty
    end
  end

  describe "uploads:regenerate_missing_optimized" do
    it "regenerates a thumbnail in the upload directory but not in the seeded images directory" do
      upload = Fabricate(:upload, extension: "svg")
      thumbnail = Fabricate(:optimized_image, upload: upload, extension: ".svg")
      seeded_url = "/images/thumbnail.svg"
      Fabricate(:optimized_image, upload: upload, url: seeded_url, extension: ".svg", width: 50)

      Dir.mktmpdir do |public_dir|
        Rails.stubs(:public_path).returns(Pathname.new(public_dir))
        original = File.join(public_dir, upload.url)
        FileUtils.mkdir_p(File.dirname(original))
        svg = '<svg xmlns="http://www.w3.org/2000/svg"/>'
        File.write(original, svg)

        capture_stdout { invoke_rake_task("uploads:regenerate_missing_optimized") }

        expect(File.read(File.join(public_dir, thumbnail.url))).to eq(svg)
        expect(File.exist?(File.join(public_dir, seeded_url))).to eq(false)
      end
    end
  end

  describe "uploads:clean_up" do
    it "does not delete records with URLs outside local storage" do
      upload = Fabricate(:upload_s3)
      local = Fabricate(:upload)

      Dir.mktmpdir do |public_dir|
        Rails.stubs(:public_path).returns(Pathname.new(public_dir))
        STDIN.stubs(:gets).returns("n\n")
        local_path = File.join(public_dir, local.url)
        FileUtils.mkdir_p(File.dirname(local_path))
        File.write(local_path, "a")

        capture_stdout { invoke_rake_task("uploads:clean_up") }

        expect(Upload.exists?(upload.id)).to eq(true)
        expect(File.read(local_path)).to eq("a")
      end
    end
  end

  describe "uploads:downsize" do
    def invoke_task
      capture_stdout { invoke_rake_task("uploads:downsize") }
    end

    before { STDIN.stubs(:beep) }

    fab!(:upload) do
      Fabricate(:image_upload, width: 200, height: 200).tap { |upload| upload.save! }
    end

    it "corrects upload attributes" do
      upload.update!(thumbnail_height: 0)

      expect { invoke_task }.to change { upload.reload.thumbnail_height }.to(200)
    end

    it "updates attributes of uploads that are over the size limit" do
      upload.update!(thumbnail_height: 0)
      SiteSetting.max_image_size_kb = 1

      expect { invoke_task }.to change { upload.reload.thumbnail_height }.to(200)
    end
  end
end
