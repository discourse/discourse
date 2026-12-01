# frozen_string_literal: true

class DiscardLegacyHouseCreativesBacklog < ActiveRecord::Migration[8.1]
  # Restricted creatives used to be broadcast in full here, to every logged in
  # user, and stay readable from this backlog until it is trimmed.
  LEGACY_CHANNEL = "/site/house-creatives/logged-in"

  def up
    # Nothing was ever published on the channel: skip, rather than create keys
    # and a stray message on sites that never configured a house ad.
    return if MessageBus.last_id(LEGACY_CHANNEL).to_i.zero?

    backend = MessageBus.backend_instance
    clear_every = backend.clear_every

    # A backlog is only trimmed when a publication lands on a multiple of
    # clear_every, so force it here instead of waiting for one to come round.
    backend.clear_every = 1

    # The empty set also clears the leaked creatives from the memory of a client
    # still holding the channel open. Do not add a :max_backlog_age here:
    # MessageBus#publish reads the two options with `age || size`, which drops
    # :max_backlog_size when both are set.
    MessageBus.publish(
      LEGACY_CHANNEL,
      { settings: {}, creatives: {} },
      group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      max_backlog_size: 1,
      queue_in_memory: false,
    )
  ensure
    backend&.clear_every = clear_every
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
