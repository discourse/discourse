# frozen_string_literal: true

module EmailControllerHelper
  class DigestEmailUnsubscriber < UserOptionUnsubscriber
    private

    def unsubscribed_options
      { email_digests: false }
    end
  end
end
