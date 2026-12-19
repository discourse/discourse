# frozen_string_literal: true

module AdminFeatureSummaries
  # Advanced › Backups: whether backups run, where they go, how much space
  # they take, and the latest ones.
  class Backups < Base
    RECENT = 5
    TAB_URL = "/admin/features/advanced/backups"

    def as_json(*)
      store = BackupRestore::BackupStore.create
      stats = store.stats

      {
        status:,
        facts: [{ label: t("backups.location"), value: location }],
        numbers: [{ heading: t("backups.storage"), items: storage(stats) }],
        activity: {
          items:
            store
              .files
              .first(RECENT)
              .map { |file| { label: file.filename, at: file.last_modified } },
          url: "#{TAB_URL}/backups",
        },
        links: [{ label: t("backups.settings"), url: "#{TAB_URL}/settings" }],
      }
    rescue BackupRestore::BackupStore::StorageError => e
      { status: { state: "error", label: t("backups.status.storage_error", message: e.message) } }
    end

    private

    def status
      if !SiteSetting.enable_backups
        { state: "off", label: t("backups.status.off") }
      elsif BackupRestore.is_operation_running?
        { state: "on", label: t("backups.status.running") }
      elsif SiteSetting.backup_frequency.positive?
        { state: "on", label: t("backups.status.automatic", count: SiteSetting.backup_frequency) }
      else
        { state: "on", label: t("backups.status.manual") }
      end
    end

    def location
      t("backups.locations.#{SiteSetting.backup_location}", default: SiteSetting.backup_location)
    end

    def storage(stats)
      [
        { label: t("backups.count"), value: stats[:count], url: "#{TAB_URL}/backups" },
        size(t("backups.used"), stats[:used_bytes]),
        (size(t("backups.free"), stats[:free_bytes]) if stats[:free_bytes]),
      ].compact
    end

    def size(label, bytes)
      { label:, value: bytes, formatted: ActiveSupport::NumberHelper.number_to_human_size(bytes) }
    end
  end
end
