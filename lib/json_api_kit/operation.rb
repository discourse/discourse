# frozen_string_literal: true

module JsonApiKit
  class Operation
    attr_reader :resource

    def initialize(resource:)
      @resource = resource
    end

    def subject = resource

    def document
      raise NotImplementedError, "#{self.class} must implement #document."
    end

    def query_input = document.input_class

    def success_statuses = %w[200]

    def body = Request::Body::Empty

    def compatible_with?(http_method) = allows_http_method?(HttpMethod.for(http_method))

    def ==(other)
      other.instance_of?(self.class) && other.resource == resource
    end

    def eql?(other) = self == other

    def hash = [self.class, resource].hash

    private

    def allows_http_method?(http_method) = http_method.get?
  end
end
