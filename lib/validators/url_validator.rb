# frozen_string_literal: true

class UrlValidator < ActiveModel::EachValidator
  def validate_each(record, attribute, value)
    if value.present?
      valid =
        if value.to_s.length > UrlHelper::MAX_URL_LENGTH
          false
        else
          begin
            uri = URI.parse(value)
            uri.is_a?(URI::HTTP) && !uri.host.nil? && uri.host.include?(".")
          rescue URI::Error => e
            if (e.message =~ /URI must be ascii only/)
              begin
                value = UrlHelper.encode(value)
                retry
              rescue Addressable::URI::InvalidURIError
                false
              end
            end
          end
        end

      unless valid
        record.errors.add(attribute, options[:message] || I18n.t("errors.messages.invalid"))
      end
    end
  end
end
