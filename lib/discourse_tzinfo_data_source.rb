# frozen_string_literal: true

require "tzinfo"

# Reads canonical timezones from system binary TZif files under /usr/share/zoneinfo
# instead of compiling hundreds of tzinfo-data Ruby definition files into bytecode,
# while falling back to tzinfo-data for legacy aliases (e.g. CET, Japan) omitted
# when tzdata-legacy is not installed.
class DiscourseTzinfoDataSource < TZInfo::DataSources::ZoneinfoDataSource
  def initialize(*args)
    super
    @ruby_fallback = TZInfo::DataSources::RubyDataSource.new
    zoneinfo_data = super_data_timezone_identifiers
    zoneinfo_linked = super_linked_timezone_identifiers
    @zoneinfo_identifiers = (zoneinfo_data + zoneinfo_linked).to_set

    fallback_data =
      @ruby_fallback.data_timezone_identifiers.reject { |id| @zoneinfo_identifiers.include?(id) }
    fallback_linked =
      @ruby_fallback.linked_timezone_identifiers.reject { |id| @zoneinfo_identifiers.include?(id) }

    @merged_data_identifiers = (zoneinfo_data + fallback_data).sort!.freeze
    @merged_linked_identifiers = (zoneinfo_linked + fallback_linked).sort!.freeze
    @merged_timezone_identifiers =
      (@merged_data_identifiers + @merged_linked_identifiers).sort!.freeze
  end

  alias_method :super_data_timezone_identifiers, :data_timezone_identifiers
  alias_method :super_linked_timezone_identifiers, :linked_timezone_identifiers

  def data_timezone_identifiers
    @merged_data_identifiers || super
  end

  def linked_timezone_identifiers
    @merged_linked_identifiers || super
  end

  def timezone_identifiers
    @merged_timezone_identifiers || super
  end

  protected

  def load_timezone_info(identifier)
    if @zoneinfo_identifiers.include?(identifier)
      super
    else
      @ruby_fallback.send(:load_timezone_info, identifier)
    end
  end
end
