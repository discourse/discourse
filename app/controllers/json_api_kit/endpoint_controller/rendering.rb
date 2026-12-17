# frozen_string_literal: true

module JsonApiKit
  class EndpointController
    module Rendering
      extend ActiveSupport::Concern

      included do
        before_action :set_json_format

        rescue_from(Discourse::InvalidAccess, Resource::UnreadableAttribute) do
          render_document(Document::Errors.new(Forbidden.new))
        end

        rescue_from(Discourse::NotFound) { render_document(Document::Errors.new(NotFound.new)) }

        rescue_from(RateLimiter::LimitExceeded) do |error|
          with_resolved_locale do
            render_document(
              Document::Errors.new(
                TooManyRequests.new(
                  error.description,
                  retry_after: error.available_in,
                  error_code: error.error_code,
                ),
              ),
            )
          end
        end

        rescue_from(Request::Invalid) do |error|
          render_document(Document::Errors.new(*error.refusals))
        end

        rescue_from(Error) { |error| render_document(Document::Errors.new(error)) }
      end

      def rescue_with_handler(*)
        super || render_server_error(*)
      end

      private

      def set_json_format = request.format = :json

      def handle_unverified_request
        raise UnverifiedRequest unless is_api? || is_user_api?
      end

      def render_document(document, **options)
        options = { status: document.status, content_type: Pagination::Profile::MEDIA_TYPE }.merge(
          options,
        )
        response.headers.merge!(document.headers(status: options.fetch(:status)))
        render json: document.to_h, **options
      end

      def render_server_error(error)
        Discourse.warn_exception(error, message: "JSON:API request failed")
        render_document(Document::Errors.new(InternalServerError.new))
      end
    end
  end
end
