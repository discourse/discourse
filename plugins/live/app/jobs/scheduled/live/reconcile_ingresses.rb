# frozen_string_literal: true

module Jobs
  module Live
    # Reconciles tracked LiveKit Ingress sessions so orphaned or idle OBS
    # streams are cleaned up even when LiveKit webhooks are not configured.
    class ReconcileIngresses < ::Jobs::Scheduled
      every 2.minutes
      sidekiq_options retry: false
      cluster_concurrency 1

      def execute(_args)
        return unless SiteSetting.live_enabled
        return unless ::Live::Livekit.configured?
        return if ::Live::ParticipantTracker.active_ingress_room_ids.empty?

        ::Live::IngressManager.reconcile_pending!
      end
    end
  end
end
