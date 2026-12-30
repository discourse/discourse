# frozen_string_literal: true

module DiscourseDataExplorer
  class ReportGenerator
    def self.generate(query_id, query_params, recipients, opts = {})
      query = DiscourseDataExplorer::Query.find(query_id)
      return [] if recipients.empty? && Array(opts[:recipient_user_ids]).empty?

      recipients =
        filter_recipients_by_query_access(
          recipients,
          query,
          users_from_group: opts[:users_from_group],
          recipient_user_ids: opts[:recipient_user_ids],
        )
      params = params_to_hash(query_params)
      result = run_query(query, params)

      return [] if opts[:skip_empty] && result[:pg_result].ntuples.zero?
      table =
        ResultToMarkdown.convert(result[:pg_result], render_url_columns: opts[:render_url_columns])

      build_report_pms(query, table, recipients, attach_csv: opts[:attach_csv], result:)
    end

    def self.generate_post(query_id, query_params, opts = {})
      query = DiscourseDataExplorer::Query.find(query_id)
      params = params_to_hash(query_params)
      result = run_query(query, params)

      return {} if opts[:skip_empty] && result[:pg_result].ntuples.zero?
      table =
        ResultToMarkdown.convert(result[:pg_result], render_url_columns: opts[:render_url_columns])

      build_report_post(query, table, attach_csv: opts[:attach_csv], result:)
    end

    def self.run_query(query, params)
      result = DataExplorer.run_query(query, params)
      query.record_run!
      raise result[:error] if result[:error]

      result
    end

    def self.params_to_hash(query_params)
      params = JSON.parse(query_params)

      params.to_h { |p| p.is_a?(Hash) ? [p["key"], p["value"]] : p }
    end

    def self.build_report_pms(query, table = "", targets = [], attach_csv: false, result: nil)
      appendix = upload_appendix(query, result, attach_csv:)

      targets.map do |entry|
        name, type, target_value = entry.length == 3 ? entry : [entry[0], entry[1], entry[0]]

        {
          "title" =>
            I18n.t("data_explorer.report_generator.private_message.title", query_name: query.name),
          "target_#{type}s" => Array(target_value),
          "raw" =>
            I18n.t(
              "data_explorer.report_generator.private_message.body",
              recipient_name: name,
              query_name: query.name,
              table: table,
              base_url: Discourse.base_url,
              query_id: query.id,
              created_at: Time.zone.now.strftime("%Y-%m-%d at %H:%M:%S"),
              timezone: Time.zone.name,
            ) + appendix,
        }
      end
    end

    def self.build_report_post(query, table = "", attach_csv: false, result: nil)
      {
        "raw" =>
          I18n.t(
            "data_explorer.report_generator.post.body",
            query_name: query.name,
            table: table,
            base_url: Discourse.base_url,
            query_id: query.id,
            created_at: Time.zone.now.strftime("%Y-%m-%d at %H:%M:%S"),
            timezone: Time.zone.name,
          ) + upload_appendix(query, result, attach_csv:),
      }
    end

    def self.upload_appendix(query, result, attach_csv:)
      return "" unless attach_csv

      upload = create_csv_upload(query, result)
      return "" unless upload.persisted?

      "\n\n" +
        I18n.t(
          "data_explorer.report_generator.upload_appendix",
          filename: upload.original_filename,
          short_url: upload.short_url,
        )
    end

    def self.create_csv_upload(query, result)
      tmp_filename =
        "#{query.slug}@#{Slug.for(Discourse.current_hostname, "discourse")}-#{Date.today}.dcqresult.csv"
      tmp = Tempfile.new(tmp_filename)
      tmp.write(ResultFormatConverter.convert(:csv, result))
      tmp.rewind
      UploadCreator.new(tmp, tmp_filename, type: "csv_export").create_for(Discourse.system_user.id)
    end

    def self.filter_recipients_by_query_access(
      recipients,
      query,
      users_from_group: false,
      recipient_user_ids: nil
    )
      use_ids = !recipient_user_ids.nil?
      users =
        if use_ids
          User.where(id: Array(recipient_user_ids)).includes(:groups).to_a
        else
          User.where(username: recipients).includes(:groups).to_a
        end
      groups = Group.where(name: recipients).to_a
      emails = recipients - users.map(&:username) - groups.map(&:name)

      query_group_ids = [Group::AUTO_GROUPS[:admins]].concat(query.groups.pluck(:group_id)).uniq

      group_targets =
        if users_from_group
          rows =
            User
              .joins(:group_users)
              .where(group_users: { group_id: groups.map(&:id) })
              .where(
                "users.admin OR EXISTS (
                SELECT 1 FROM group_users gu
                WHERE gu.user_id = users.id
                AND gu.group_id IN (?)
              )",
                query_group_ids,
              )
              .distinct
              .pluck(:id, :username)
          if use_ids
            rows.map { |id, username| [username, "user_id", id] }
          else
            rows.map { |_id, username| [username, "username"] }
          end
        else
          groups.filter_map do |group|
            [group.name, "group_name"] if query_group_ids.include?(group.id)
          end
        end

      user_targets =
        users.filter_map do |user|
          next unless user.guardian.user_can_access_query?(query)

          use_ids ? [user.username, "user_id", user.id] : [user.username, "username"]
        end

      group_targets + user_targets + emails.filter_map { |e| [e, "email"] if Email.is_valid?(e) }
    end
  end
end
