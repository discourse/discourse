# frozen_string_literal: true

module MessageBusRecipientOptions
  RECIPIENT_OPTIONS = %i[user_ids group_ids client_ids].freeze
  private_constant :RECIPIENT_OPTIONS

  def publish(channel, data, opts = nil, **options)
    options = { **opts, **options } if opts
    recipients = options.slice(*RECIPIENT_OPTIONS)
    if recipients.any? && !options.key?(:to)
      options = { **options.except(*RECIPIENT_OPTIONS), to: audience_from_options(**recipients) }
    end

    super(channel, data, **options)
  end

  private

  def audience_from_options(**options)
    if options.values.none? && options.keys != [:group_ids]
      raise ArgumentError, "#{options.keys.join(" and ")} cannot be nil, use to: :everyone instead"
    end

    client_ids = options[:client_ids]
    recipients =
      { user: options[:user_ids], group: options[:group_ids] }.compact
        .map { |type, ids| audience(type, any_of: ids.to_a.compact) }
        .reduce(:or) || audience(:everyone)

    client_ids ? recipients.and(:client, any_of: client_ids.to_a.compact) : recipients
  end
end

MessageBus.singleton_class.prepend(MessageBusRecipientOptions)
