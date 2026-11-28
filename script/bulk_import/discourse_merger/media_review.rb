# frozen_string_literal: true

require "nokogiri"
require_relative "workbook"
require_relative "media_previews"
require_relative "upload_diagnostics"

module BulkImport::DiscourseMerge
  class MediaReview
    include LocalUploadFiles

    HEADERS = [
      "Decision",
      "Site",
      "Upload ID",
      "Used in",
      "Media",
      "Issue",
      "Stored file",
      "Actual SHA-256",
      "Preview",
    ].freeze

    def initialize(configuration, inventory = Inventory.new(configuration))
      @configuration, @inventory = configuration, inventory
      @directory = configuration.directory
      @rows = {}
      @files = {}
    end

    attr_reader :rows, :files

    def inspect_local(side, records, approvals, retained = nil)
      root = @configuration.data["#{side}_upload_root"]
      return unless root
      unresolved = []
      records.each do |row|
        id = Integer(row.fetch("id"))
        next unless id.positive?
        relative = relative_path(row.fetch("url"), "uploads")
        file = Artifacts.upload_path(root, relative, existing: false)
        size = row["filesize"]&.to_i
        expected = row["original_sha1"].presence || row.fetch("sha1")
        approved = approvals.digest_for(side, id, relative, expected, size)
        reused = retained&.reused?("uploads", id)
        raise Error, "Approved original collides with retained upload #{id}" if approved && reused
        next if reused && !file.file?
        sha1, sha256 = file.file? ? file_digests(file) : [nil, nil]
        if approved && (!file.file? || size != file.size || sha256 != approved)
          raise Error,
                "Approved bytes changed for #{side} original #{id}; inspect and renew the approval"
        end
        next if file.file? && (size.nil? || size == file.size) && (approved || sha1 == expected)
        issue =
          if !file.file?
            "Absent locally"
          elsif size && file.size != size
            "Size mismatch"
          else
            "Digest mismatch"
          end
        unresolved << [
          row,
          {
            "side" => side,
            "id" => id,
            "relative_key" => relative,
            "recorded_sha1" => expected,
            "size" => size,
            "sha256" => sha256,
            "issue" => issue,
          },
        ]
      end
      return if unresolved.empty?
      wanted = unresolved.map { |_, evidence| evidence["size"] }.to_set
      candidates = {}
      [
        Pathname(root).join("original"),
        Rails.root.join("themes"),
        @directory.join("media-replacements", side),
      ].each do |base|
        next unless base.directory?
        base
          .glob("**/*")
          .each do |candidate|
            unless candidate.file? && wanted.include?(candidate.size) &&
                     candidate.realpath == candidate
              next
            end
            candidates[[candidate.size, Digest::SHA1.file(candidate).hexdigest]] ||= candidate
          end
      end
      unresolved.each do |row, evidence|
        key = [side, evidence["relative_key"]]
        match = candidates[evidence.values_at("size", "recorded_sha1")]
        if match
          @files[key] = match
        else
          evidence["source_sha1"] = row["sha1"]
          evidence["can_omit"] = side == "source" &&
            !retained&.reused?("uploads", evidence["id"]) && row["secure"] == "f" &&
            !row["access_control_post_id"]
          @rows[[side, evidence["id"]]] = evidence
        end
      end
    end

    # Discourse names a generated poster after the video's SHA-1. Posts often
    # reference only the video, with the poster added when the HTML is cooked.
    USES_SQL = <<~SQL
      WITH media AS (
        SELECT u.id,u.id AS referenced_id,NULL::text AS video_url FROM uploads u
        WHERE u.id=ANY($1::bigint[])
        UNION ALL
        SELECT u.id,v.id,v.url FROM uploads u JOIN uploads v
          ON v.sha1=split_part(u.original_filename,'.',1)
        WHERE u.id=ANY($1::bigint[]) AND u.id<>v.id
          AND lower(v.extension) IN ('mp4','webm','mov','m4v','ogg','ogv')
          AND lower(u.extension) IN ('jpg','jpeg','png','webp')
      )
      SELECT m.id,m.video_url,p.topic_id,p.post_number,r.target_type
      FROM media m JOIN upload_references r ON r.upload_id=m.referenced_id
      LEFT JOIN posts p ON r.target_type='Post' AND p.id=r.target_id
      ORDER BY m.id,p.topic_id,p.post_number,r.target_type,m.video_url
    SQL

    def context(side, ids)
      result = []
      @inventory.connect(side) do |pg|
        ids.each_slice(500) do |batch|
          found =
            pg
              .exec_params(USES_SQL, ["{#{batch.join(",")}}"])
              .group_by { |r| Integer(r.fetch("id")) }
          batch.each do |id|
            evidence = @rows.fetch([side, id])
            found
              .fetch(id, [{}])
              .each do |row|
                use =
                  if row["post_number"]
                    "#{@configuration.data.fetch("#{side}_url")}/t/#{row["topic_id"]}/#{row["post_number"]}"
                  else
                    row["target_type"] || "No recorded use"
                  end
                media =
                  row["video_url"] ? video_status(pg, side, row.fetch("video_url")) : "Original"
                result << [
                  "Pending",
                  side,
                  id.to_s,
                  use,
                  media,
                  evidence["issue"],
                  evidence["relative_key"],
                  evidence["sha256"].to_s,
                ]
              end
          end
        end
      end
      result.uniq.sort_by { |row| row.values_at(1, 2, 3, 4) }
    end

    def video_status(pg, side, url)
      @video_status ||= {}
      @video_status[[side, url]] ||= begin
        record =
          pg.exec_params(
            "SELECT sha1,original_sha1,filesize FROM uploads WHERE url=$1",
            [url],
          ).first
        file =
          Artifacts.upload_path(
            @configuration.data.fetch("#{side}_upload_root"),
            relative_path(url, "uploads"),
            existing: false,
          )
        if record && file.file? && file.size == record["filesize"].to_i &&
             Digest::SHA1.file(file).hexdigest ==
               (record["original_sha1"].presence || record["sha1"])
          "Video poster (video bytes verified)"
        else
          "Video poster (check video)"
        end
      end
    end

    def export
      require "rubyXL"
      require "rubyXL/convenience_methods"
      rows = @rows.keys.group_by(&:first).flat_map { |side, keys| context(side, keys.map(&:last)) }
      rows.each do |_, side, id, use, *_|
        @rows.fetch([side, Integer(id)])["can_omit"] = false unless use.start_with?(
          @configuration.data.fetch("#{side}_url") + "/t/",
        )
      end
      workbook = RubyXL::Workbook.new
      sheet = workbook[0]
      sheet.sheet_name = "Media decisions"
      ([HEADERS] + rows).each_with_index do |values, index|
        values.each_with_index { |value, column| sheet.add_cell(index, column, value) }
        next if index.zero?
        sheet[index][0].change_fill("FFF2CC")
        sheet[index][3].add_hyperlink(values[3]) if values[3].start_with?("https://", "http://")
      end
      [18, 15, 12, 60, 36, 22, 55, 68, 30].each_with_index do |w, i|
        sheet.change_column_width(i, w)
      end
      help = workbook.add_worksheet("Instructions")
      [
        "Review target #{@configuration.data.dig("preupload_locations", "write")}. Retained destination #{@configuration.data.dig("preupload_locations", "read_prefixes", "destination") || "(none)"}.",
        "Edit Decision on Media decisions. Give every use of one upload the same decision.",
        "Confirmed accepts the reviewed same-size file. Check the preview against its use.",
        "Omit requests an unavailable attachment marker for a public post, or removes its video poster.",
        "Pending keeps the finding open. For an exact replacement place verified bytes in media-replacements/SITE/ inside the project and rerun preparation.",
      ].each_with_index { |line, i| help.add_cell(i, 0, line) }
      help.change_column_width(0, 120)
      token = SecureRandom.hex(16)
      workbook.add_worksheet("Review identity").add_cell(0, 0, token)
      record = {
        "token" => token,
        "target" =>
          @configuration.data.fetch(
            "reviewed_upload_target",
            @configuration.data["preupload_locations"],
          ),
        "project_sha256" => @configuration.sha256,
        "rows" => rows,
        "evidence" => @rows.values,
      }
      bytes = MediaPreviews.embed(workbook.stream.string, rows, @configuration)
      Artifacts.write(@directory.join("media-review.xlsx"), bytes)
      Configuration.write(@directory.join("media-review.json"), record)
    end

    # Check direct attachment columns, including plugin columns. Posts and topics
    # support an empty image, and the importer skips omitted attachment joins.
    def self.check_other_uses!(connection, ids)
      ignored = %w[posts topics optimized_images upload_references user_uploads]
      columns = connection.exec(<<~SQL)
        SELECT c.table_name,c.column_name FROM information_schema.columns c
        JOIN information_schema.tables t USING (table_schema,table_name)
        WHERE c.table_schema='public' AND t.table_type='BASE TABLE'
          AND c.data_type IN ('integer','bigint') AND
          (c.column_name ~ '(^|_)upload_id$' OR c.column_name='uploaded_avatar_id')
      SQL
      columns.each do |col|
        name, key = col.values_at("table_name", "column_name")
        next if ignored.include?(name)
        table = PG::Connection.quote_ident(name)
        column = PG::Connection.quote_ident(key)
        row =
          connection.exec_params(
            "SELECT #{column} FROM #{table} WHERE #{column}=ANY($1::bigint[]) LIMIT 1",
            ["{#{ids.join(",")}}"],
          ).first
        if row
          raise Error,
                "Source upload #{row.fetch(key)} is used by #{name}.#{key}; supply verified bytes"
        end
      end
    end

    def self.validate_omissions!(connection, entries, configuration)
      return if entries.empty?
      ids = entries.map { |entry| Integer(entry.fetch("id")) }
      check_other_uses!(connection, ids)
      params = ["{#{ids.join(",")}}"]
      records =
        connection
          .exec_params("SELECT * FROM uploads WHERE id=ANY($1::bigint[])", params)
          .index_by { |r| Integer(r.fetch("id")) }
      rows = connection.exec_params(USES_SQL, params).group_by { |r| Integer(r.fetch("id")) }
      entries.each do |entry|
        used = rows.fetch(entry.fetch("id"), [])
        row = records[entry.fetch("id")]
        unless row && row["secure"] == "f" && !row["access_control_post_id"] && used.any? &&
                 used.all? { |r| r["target_type"] == "Post" && r["post_number"] }
          raise Error, "Omitted upload #{entry.fetch("id")} changed access or use; review it again"
        end
        links =
          used
            .map do |r|
              "#{configuration.data.fetch("source_url")}/t/#{r.fetch("topic_id")}/#{r.fetch("post_number")}"
            end
            .uniq
            .sort
        recorded_sha1 = row["original_sha1"].presence || row.fetch("sha1")
        unless links == entry.fetch("uses") && row.fetch("sha1") == entry.fetch("source_sha1") &&
                 recorded_sha1 == entry.fetch("recorded_sha1") &&
                 row.fetch("filesize").to_i == entry.fetch("size") &&
                 row.fetch("url").end_with?("/#{entry.fetch("relative_key")}")
          raise Error,
                "Omitted upload #{entry.fetch("id")} or its references changed; review it again"
        end
      end
    end

    def import(input)
      require "rubyXL"
      require "rubyXL/convenience_methods"
      File.open(@directory.join("workflow.lock"), "a", 0o600) do |lock|
        unless lock.flock(File::LOCK_EX | File::LOCK_NB)
          raise Error, "Another workflow command is active"
        end
        raise Error, "Use a fresh project after apply" if @directory.join("active-run.json").exist?
        path = @directory.join("media-review.json")
        raise Error, "Run prepare-uploads to generate a current review" unless path.file?
        record = JSON.parse(path.read)
        bytes = input.read(64 * 1024 * 1024 + 1)
        raise Error, "Media workbook exceeds 64 MiB" if bytes.bytesize > 64 * 1024 * 1024
        workbook = Workbook.parse(bytes)
        sheet = workbook["Media decisions"]
        unless sheet &&
                 HEADERS.each_with_index.all? { |header, i| sheet[0]&.[](i)&.value == header } &&
                 workbook["Review identity"]&.[](0)&.[](0)&.value == record["token"] &&
                 @configuration.sha256 == record["project_sha256"]
          raise Error, "Returned media workbook belongs to another review or storage configuration"
        end
        rows =
          sheet
            .sheet_data
            .rows
            .drop(1)
            .map do |row|
              (0...8).map do |index|
                cell = row&.[](index)
                raise Error, "Media review cells must contain literal values" if cell&.formula
                cell&.value.to_s
              end
            end
        unless rows.map { |row| row.drop(1) }.sort ==
                 record.fetch("rows").map { |row| row.drop(1) }.sort
          raise Error, "Media evidence changed; edit only the Decision cells"
        end
        evidence = record.fetch("evidence").index_by { |r| r.values_at("side", "id") }
        @rows = evidence
        decisions = rows.reject { |r| r.first == "Pending" }
        decisions
          .group_by { |r| r[1] }
          .each do |side, group|
            current = context(side, group.map { |r| Integer(r[2]) }.uniq)
            unless current.map { |r| r.drop(1) }.sort == group.map { |r| r.drop(1) }.sort
              raise Error, "Reviewed media uses changed; rerun preparation and review"
            end
          end
        diagnostics = UploadDiagnostics.new(@configuration, @inventory)
        path, manifest = diagnostics.approval_manifest
        approved = []
        omitted = []
        rows
          .group_by { |row| [row[1], Integer(row[2])] }
          .each do |(side, id), uses|
            choices = uses.map(&:first).uniq
            raise Error, "Conflicting decisions for #{side} #{id}" unless choices.one?
            next if choices.first == "Pending"
            reviewed = evidence.fetch([side, id])
            if choices.first == "Omit"
              unless reviewed["can_omit"]
                raise Error, "Cannot omit this use of #{side} #{id}; supply verified bytes"
              end
              live = nil
              diagnostics.each(side, id) { |r| live = r if r[:table] == "uploads" }
              unless live &&
                       live.values_at(:relative_key, :recorded_sha1, :recorded_size, :sha256) ==
                         reviewed.values_at("relative_key", "recorded_sha1", "size", "sha256")
                raise Error, "Omission evidence changed for #{side} #{id}"
              end
              if manifest.fetch("entries").any? { |r| r["side"] == side && r["id"] == id }
                raise Error, "Original #{id} already has an exact-byte approval"
              end
              omitted << reviewed.merge("uses" => uses.map { |r| r[3] }.uniq.sort)
              next
            end
            unless choices.first == "Confirmed"
              raise Error, "Choose Confirmed, Omit or Pending for #{side} #{id}"
            end
            entry = diagnostics.checked_entry(side, id, reviewed.fetch("sha256"))
            unless entry.values_at(:relative_key, :recorded_sha1, :recorded_size) ==
                     reviewed.values_at("relative_key", "recorded_sha1", "size")
              raise Error, "Recorded upload changed: #{side} #{id}"
            end
            approved << entry
          end
        unless omitted.empty?
          @inventory.connect("source") do |pg|
            self.class.validate_omissions!(pg, omitted, @configuration)
          end
          @inventory.connect("destination") do |pg|
            omitted.each do |entry|
              if pg.exec_params(
                   "SELECT 1 FROM uploads WHERE id>0 AND sha1=$1 LIMIT 1",
                   [entry.fetch("source_sha1")],
                 ).any?
                raise Error, "Resolve the retained upload collision for #{entry.fetch("id")}"
              end
            end
          end
          prior = Array(manifest["omissions"]).index_by { |r| r["id"] }
          omitted.each { |r| prior[r.fetch("id")] = r }
          manifest["omissions"] = prior.values
        end
        diagnostics.save_entries(path, manifest, approved) if approved.any? || omitted.any?
        approved.size + omitted.size
      end
    end
  end
end
