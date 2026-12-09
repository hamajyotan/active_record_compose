# frozen_string_literal: true

module ActiveRecordCompose
  module Attributes
    # @private
    class Delegation
      # @return [Symbol] The attribute name as symbol
      attr_reader :attribute

      def initialize(attribute:, to:, allow_nil: false)
        @attribute = attribute.to_sym
        @to = to.to_sym
        @allow_nil = !!allow_nil

        freeze
      end

      def define_delegated_attribute(klass)
        klass.define_attribute_method(attribute)
        klass.delegate(reader, writer, to:, allow_nil:)
      end

      def undefine_delegated_attribute(klass)
        [ reader, writer ].each do |method_name|
          klass.remove_method(method_name) if klass.method_defined?(method_name, false)
        end
      end

      # @return [String] The attribute name as string
      def attribute_name = attribute.to_s

      private

      attr_reader :to, :allow_nil

      def reader = attribute.to_s

      def writer = "#{attribute}="
    end
  end
end
