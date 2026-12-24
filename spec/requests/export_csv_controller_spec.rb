# frozen_string_literal: true

RSpec.describe ExportCsvController do
  describe "#export_entity" do
    context "when not logged in" do
      it "denies anonymous access to export_entity with a 403" do
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(403)
      end
    end

    context "while logged in as normal user" do
      fab!(:user)
      fab!(:user2, :user)
      before { sign_in(user) }

      it "enqueues user archive job" do
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(200)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(1)

        job_data = Jobs::ExportUserArchive.jobs.first["args"].first
        expect(job_data["user_id"]).to eq(user.id)
      end

      it "does not enqueue an export job after reaching the rate limit" do
        UserExport.create(file_name: "user-archive-codinghorror-150116-003249", user_id: user.id)
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(422)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(0)
      end

      it "rate limits repeated archive requests while the export job is pending" do
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")

        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("csv_export.rate_limit_error"),
        )
        expect(Jobs::ExportUserArchive.jobs.size).to eq(1)
      end

      it "releases the reservation if enqueuing the job raises" do
        Jobs::ExportUserArchive.stubs(:client_push).raises("boom").once
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(500)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(0)

        Jobs::ExportUserArchive.unstub(:client_push)
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }
        expect(response.status).to eq(200)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(1)
      end

      it "returns 404 when normal user tries to export admin entity" do
        post "/export_csv/export_entity.json", params: { entity: "staff_action" }
        expect(response.status).to eq(422)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
      end

      it "does not allow a normal user to export another user's archive" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "user_archive",
               args: {
                 export_user_id: user2.id,
               },
             }
        expect(response.status).to eq(422)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(0)
      end

      it "correctly logs the entity export" do
        post "/export_csv/export_entity.json", params: { entity: "user_archive" }

        log_entry = UserHistory.last
        expect(log_entry.action).to eq(UserHistory.actions[:entity_export])
        expect(log_entry.acting_user_id).to eq(user.id)
        expect(log_entry.subject).to eq("user_archive")
      end
    end

    context "while logged in as an admin" do
      fab!(:user)
      fab!(:admin)
      before { sign_in(admin) }

      it "enqueues export job" do
        post "/export_csv/export_entity.json", params: { entity: "staff_action" }
        expect(response.status).to eq(200)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(1)

        job_data = Jobs::ExportCsvFile.jobs.first["args"].first
        expect(job_data["entity"]).to eq("staff_action")
        expect(job_data["user_id"]).to eq(admin.id)
      end

      it "does not rate-limit exports for staff" do
        UserExport.create(file_name: "screened-email-150116-010145", user_id: admin.id)
        post "/export_csv/export_entity.json", params: { entity: "staff_action" }
        expect(response.status).to eq(200)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(1)

        job_data = Jobs::ExportCsvFile.jobs.first["args"].first
        expect(job_data["entity"]).to eq("staff_action")
        expect(job_data["user_id"]).to eq(admin.id)
      end

      it "allows user archives for other users" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "user_archive",
               args: {
                 export_user_id: user.id,
               },
             }
        expect(response.status).to eq(200)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(1)

        job_data = Jobs::ExportUserArchive.jobs.first["args"].first
        expect(job_data["user_id"]).to eq(user.id)
      end

      it "correctly logs the entity export" do
        post "/export_csv/export_entity.json", params: { entity: "user_list" }

        log_entry = UserHistory.last
        expect(log_entry.action).to eq(UserHistory.actions[:entity_export])
        expect(log_entry.acting_user_id).to eq(admin.id)
        expect(log_entry.subject).to eq("user_list")
      end

      it "fails requests where the entity is too long" do
        post "/export_csv/export_entity.json", params: { entity: "x" * 200 }
        expect(response.status).to eq(400)
      end

      it "fails requests where the name arg is too long" do
        post "/export_csv/export_entity.json", params: { entity: "foo", args: { name: "x" * 300 } }
        expect(response.status).to eq(400)
      end

      it "accepts comma-separated filter args like category_ids and groups" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "posters_by_member_type",
                 category_ids: "1,2",
                 groups: "new_members,staff",
               },
             }
        expect(response.status).to eq(200)

        job_data = Jobs::ExportCsvFile.jobs.last["args"].first
        expect(job_data["args"]["category_ids"]).to eq("1,2")
        expect(job_data["args"]["groups"]).to eq("new_members,staff")
      end

      it "fails requests where a filter arg is too long" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "posters_by_member_type",
                 groups: "x" * 300,
               },
             }
        expect(response.status).to eq(400)
      end
    end

    context "while logged in as a moderator" do
      fab!(:user)
      fab!(:moderator)

      before { sign_in(moderator) }

      it "does not allow moderators to export user_list" do
        post "/export_csv/export_entity.json", params: { entity: "user_list" }
        expect(response.status).to eq(422)
      end

      it "does not allow moderators to export screened_email without permission to view emails" do
        SiteSetting.moderators_view_emails = false
        post "/export_csv/export_entity.json", params: { entity: "screened_email" }
        expect(response.status).to eq(422)
      end

      it "does not allow moderators to export screened_email without permission to view IPs" do
        SiteSetting.moderators_view_emails = true
        SiteSetting.moderators_view_ips = false

        post "/export_csv/export_entity.json", params: { entity: "screened_email" }

        expect(response.status).to eq(422)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
      end

      it "allows moderators to export screened_email with permission to view emails and IPs" do
        SiteSetting.moderators_view_emails = true
        SiteSetting.moderators_view_ips = true
        post "/export_csv/export_entity.json", params: { entity: "screened_email" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")

        job_data = Jobs::ExportCsvFile.jobs.first["args"].first
        expect(job_data["entity"]).to eq("screened_email")
        expect(job_data["user_id"]).to eq(moderator.id)
      end

      it "does not allow moderators to export another user's archive" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "user_archive",
               args: {
                 export_user_id: user.id,
               },
             }
        expect(response.status).to eq(422)
        expect(Jobs::ExportUserArchive.jobs.size).to eq(0)
      end

      it "allows moderator to export other entities" do
        post "/export_csv/export_entity.json", params: { entity: "staff_action" }
        expect(response.status).to eq(200)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(1)

        job_data = Jobs::ExportCsvFile.jobs.first["args"].first
        expect(job_data["entity"]).to eq("staff_action")
        expect(job_data["user_id"]).to eq(moderator.id)
      end

      it "masks IP addresses in staff action deletion contexts without IP visibility" do
        Jobs.run_immediately!
        SiteSetting.moderators_view_ips = false
        logger = StaffActionLogger.new(Fabricate(:admin))
        matched_ip = "42.42.42.42"
        last_seen_ip = "198.51.100.7"
        ipv6_address = "2001:db8:1234::"
        unrelated_context = "Moved off 203.0.113.9"

        logger.log_user_deletion(
          Fabricate(:user, ip_address: last_seen_ip, registration_ip_address: matched_ip),
          context: I18n.t("user.destroy_reasons.same_ip_address", ip_address: matched_ip),
        )
        logger.log_user_deletion(
          Fabricate(:user),
          context: I18n.t("user.destroy_reasons.same_ip_address", ip_address: ipv6_address),
        )
        logger.log_user_deletion(Fabricate(:user), context: "Same IP address as keeper")
        logger.log_user_deletion(
          Fabricate(:user),
          context: "Deleted while reviewing Jobs::Base failures",
        )
        logger.log_username_change(
          Fabricate(:user),
          "old username",
          "new username",
          context: unrelated_context,
        )

        post "/export_csv/export_entity.json", params: { entity: "staff_action" }

        expect(response.status).to eq(200)
        rows = staff_action_export_rows(Upload.last)
        masked_context =
          I18n.t(
            "user.destroy_reasons.same_ip_address",
            ip_address: I18n.t("staff_action_logs.redacted"),
          )

        expect(
          rows.select { |row| row["action"] == "delete_user" }.map { |row| row["context"] },
        ).to contain_exactly(
          masked_context,
          masked_context,
          "Same IP address as keeper",
          "Deleted while reviewing Jobs::Base failures",
        )
        expect(rows.find { |row| row["action"] == "change_username" }["context"]).to eq(
          unrelated_context,
        )
        exported = rows.to_s
        expect(exported).not_to include(matched_ip)
        expect(exported).not_to include(last_seen_ip)
        expect(exported).not_to include(ipv6_address)
      ensure
        Upload.last&.destroy!
      end

      it "does not allow moderators to export admin-only reports" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "top_uploads",
                 start_date: "2026-01-01",
                 end_date: "2026-02-15",
               },
             }
        expect(response.status).to eq(422)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
      end

      it "does not allow moderators to export the topic_view_stats report" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "topic_view_stats",
                 start_date: "2026-01-01",
                 end_date: "2026-02-15",
               },
             }
        expect(response.status).to eq(422)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
      end

      it "allows moderators to export redacted suspicious login reports when IP viewing is disabled" do
        SiteSetting.moderators_view_ips = false

        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "suspicious_logins",
                 start_date: "2026-01-01",
                 end_date: "2026-02-15",
               },
             }

        expect(response.status).to eq(200)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(1)

        job_data = Jobs::ExportCsvFile.jobs.first["args"].first
        expect(job_data["entity"]).to eq("report")
        expect(job_data.dig("args", "name")).to eq("suspicious_logins")
      end

      it "allows moderators to export non-hidden reports" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "likes",
                 start_date: "2026-01-01",
                 end_date: "2026-02-15",
               },
             }
        expect(response.status).to eq(200)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(1)
      end

      it "rejects a report name that is not a report identifier" do
        post "/export_csv/export_entity.json",
             params: {
               entity: "report",
               args: {
                 name: "../../../../plugins/zz/plugin.rb/x_reqs",
               },
             }
        expect(response.status).to eq(400)
        expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
      end
    end
  end

  describe "#latest_user_archive" do
    context "when not logged in" do
      it "denies anonymous access to latest_user_archive with a 403" do
        get "/export_csv/latest_user_archive/1.json"
        expect(response.status).to eq(403)
      end
    end

    context "while logged in as normal user" do
      fab!(:user)
      fab!(:user2, :user)
      before { sign_in(user) }

      it "returns the latest user archive" do
        export = generate_exports(user)

        get "/export_csv/latest_user_archive/#{user.id}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["user_export"]["id"]).to eq(export.id)
      end

      it "returns nothing when the user has no archives" do
        get "/export_csv/latest_user_archive/#{user.id}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(nil)
      end

      it "does not allow a normal user to view another user's archive" do
        generate_exports(user2)
        get "/export_csv/latest_user_archive/#{user2.id}.json"
        expect(response.status).to eq(403)
      end
    end

    context "while logged in as an admin" do
      fab!(:user)
      fab!(:admin)
      before { sign_in(admin) }

      it "allows an admin to view another user's archive" do
        export = generate_exports(user)
        get "/export_csv/latest_user_archive/#{user.id}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["user_export"]["id"]).to eq(export.id)
      end
    end

    context "while logged in as a moderator" do
      fab!(:user)
      fab!(:moderator)

      before { sign_in(moderator) }

      it "does not allow a moderator to view another user's archive" do
        generate_exports(user)
        get "/export_csv/latest_user_archive/#{user.id}.json"
        expect(response.status).to eq(403)
      end
    end
  end

  def staff_action_export_rows(upload)
    rows = []
    Zip::File.open(Discourse.store.path_for(upload)) do |zip_file|
      zip_file.each do |entry|
        content = zip_file.read(entry).force_encoding(Encoding::UTF_8)
        CSV
          .parse(content.delete_prefix(Encodings::BOM), headers: true)
          .each { |row| rows << row.to_h }
      end
    end
    rows
  end

  def generate_exports(user)
    csv_file_1 = Fabricate(:upload, created_at: 1.day.ago)
    topic_1 = Fabricate(:topic, created_at: 1.day.ago)
    Fabricate(:post, topic: topic_1)
    UserExport.create!(
      file_name: "test",
      user: user,
      upload_id: csv_file_1.id,
      topic_id: topic_1.id,
      created_at: 1.day.ago,
    )

    csv_file_2 = Fabricate(:upload, created_at: 12.hours.ago)
    topic_2 = Fabricate(:topic, created_at: 12.hours.ago)
    UserExport.create!(
      file_name: "test2",
      user: user,
      upload_id: csv_file_2.id,
      topic_id: topic_2.id,
      created_at: 12.hours.ago,
    )
  end
end
