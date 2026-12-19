# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class Resources
      DiscoveryError = Class.new(Error)

      Entry = Data.define(:resource, :owner)

      def self.discover(owners: Owner.all, autoloader: Rails.autoloaders.main)
        owners.flat_map { new(it, autoloader:).discover }
      end

      private_class_method :new

      def initialize(owner, autoloader:)
        @owner = owner
        @autoloader = autoloader
      end

      def discover
        return [] unless owner.resources_dir.directory?

        eager_load

        JsonApiKit::Resource
          .descendants
          .select { owns?(it) }
          .sort_by(&:name)
          .map { Entry.new(resource: it, owner:) }
      end

      private

      attr_reader :owner, :autoloader

      def real_dir = @real_dir ||= owner.resources_dir.realpath

      def eager_load
        if (path = autoload_path)
          return autoloader.eager_load_dir(path)
        end
        return if real_dir.glob("**/*.rb").none?(&:file?)

        raise DiscoveryError,
              "Resource directory #{owner.resources_dir} for #{owner.name} is not an autoload root."
      end

      def autoload_path
        autoloader.dirs.detect { File.directory?(it) && Pathname(it).realpath == real_dir }
      end

      def owns?(resource)
        return false if resource.name.blank?

        location = Object.const_source_location(resource.name)&.first
        return false if location.blank?

        Pathname(location).realpath.to_s.start_with?("#{real_dir}/")
      rescue NameError, Errno::ENOENT
        false
      end
    end
  end
end
