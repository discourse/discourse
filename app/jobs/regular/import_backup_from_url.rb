# frozen_string_literal: true

require "backup_restore"
require "backup_restore/url_importer"

module Jobs
  class ImportBackupFromUrl < ::Jobs::Base
    sidekiq_options queue: "critical", retry: false

    # Each import budgets the available disk space for itself.
    cluster_concurrency 1

    def execute(args)
      url = args[:url]
      raise Discourse::InvalidParameters.new(:url) if url.blank?

      user = User.find_by(id: args[:user_id])

      begin
        filename = BackupRestore::UrlImporter.new(url).import
      rescue => err
        notify(user, :backup_import_failed, url: url, error: err.message) if user
        raise
      end

      publish_backup_list
      notify(user, :backup_import_succeeded, filename: filename) if user
    end

    private

    def publish_backup_list
      store = BackupRestore::BackupStore.create
      data =
        ActiveModel::ArraySerializer.new(store.files, each_serializer: BackupFileSerializer).as_json
      MessageBus.publish("/admin/backups", data, group_ids: [Group::AUTO_GROUPS[:staff]])
    end

    def notify(user, type, data)
      SystemMessage.create_from_system_user(user, type, data)
    rescue => err
      Rails.logger.warn("Failed to notify user ##{user.id} about backup import: #{err.message}")
    end
  end
end
