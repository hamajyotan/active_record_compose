# frozen_string_literal: true

require "set"
require "active_support/parameter_filter"
require_relative "attributes"

module ActiveRecordCompose
  # It provides #inspect behavior.
  # It tries to replicate the inspect format provided by ActiveRecord as closely as possible.
  #
  # @example
  #   class Model < ActiveRecordCompose::Model
  #     def initialize(ar_model)
  #       @ar_model = ar_model
  #       super
  #     end
  #
  #     attribute :foo, :date, default: -> { Date.today }
  #     delegate_attribute :bar, to: :ar_model
  #
  #     private attr_reader :ar_model
  #   end
  #
  #   m = Model.new(ar_model)
  #   m.inspect  #=> #<Model:0x00007ff0fe75fe58 foo: "2025-11-14", bar: "bar">
  #
  # @example
  #   class Model < ActiveRecordCompose::Model
  #     self.filter_attributes += %i[foo]
  #
  #     # ...
  #   end
  #
  #   m = Model.new(ar_model)
  #   m.inspect  #=> #<Model:0x00007ff0fe75fe58 foo: [FILTERED], bar: "bar">
  #
  module Inspectable
    extend ActiveSupport::Concern
    include ActiveRecordCompose::Attributes

    # steep:ignore:start

    # @private
    FILTERED_MASK =
      Class.new(DelegateClass(::String)) do
        def pretty_print(pp)
          pp.text __getobj__
        end
      end.new(ActiveSupport::ParameterFilter::FILTERED).freeze
    private_constant :FILTERED_MASK

    # @private
    INSPECTING_KEY = :__active_record_compose_inspecting__
    private_constant :INSPECTING_KEY

    # steep:ignore:end

    included do
      self.filter_attributes = []
    end

    # steep:ignore:start

    class_methods do
      # Returns columns not to expose when invoking {#inspect}.
      #
      # @return [Array<Symbol>]
      # @see #inspect
      def filter_attributes
        if @filter_attributes.nil?
          superclass.filter_attributes
        else
          @filter_attributes
        end
      end

      # Specify columns not to expose when invoking {#inspect}.
      #
      # @param [Array<Symbol>] value
      # @see #inspect
      def filter_attributes=(value)
        @inspection_filter = nil
        @filter_attributes = value
      end

      # @private
      def inspection_filter
        if @filter_attributes.nil?
          superclass.inspection_filter
        else
          @inspection_filter ||= ActiveSupport::ParameterFilter.new(filter_attributes, mask: FILTERED_MASK)
        end
      end

      private

      def inherited(subclass)
        super

        subclass.class_eval do
          @inspection_filter = nil
          @filter_attributes ||= nil
        end
      end
    end

    # steep:ignore:end

    # Returns a formatted string representation of the record's attributes.
    # It tries to replicate the inspect format provided by ActiveRecord as closely as possible.
    #
    # @example
    #   class Model < ActiveRecordCompose::Model
    #     def initialize(ar_model)
    #       @ar_model = ar_model
    #       super
    #     end
    #
    #     attribute :foo, :date, default: -> { Date.today }
    #     delegate_attribute :bar, to: :ar_model
    #
    #     private attr_reader :ar_model
    #   end
    #
    #   m = Model.new(ar_model)
    #   m.inspect  #=> #<Model:0x00007ff0fe75fe58 foo: "2025-11-14", bar: "bar">
    #
    # @example use {.filter_attributes}
    #   class Model < ActiveRecordCompose::Model
    #     self.filter_attributes += %i[foo]
    #
    #     # ...
    #   end
    #
    #   m = Model.new(ar_model)
    #   m.inspect  #=> #<Model:0x00007ff0fe75fe58 foo: [FILTERED], bar: "bar">
    #
    # @return [String] formatted string representation of the record's attributes.
    # @see .filter_attributes
    def inspect
      with_inspect_recursion_guard(-> { "#<#{self.class} ...>" }) do
        inspection =
          if @attributes
            attribute_names.map { "#{_1}: #{format_attribute_for_inspect(_1)}" }.join(", ")
          else
            "not initialized"
          end

        inspection.empty? ? "#<#{self.class}>" : "#<#{self.class} #{inspection}>"
      end
    end

    # It takes a PP and pretty prints that record.
    #
    def pretty_print(pp)
      with_inspect_recursion_guard(-> { pp.text "#<#{self.class} ...>" }) do
        pp.object_address_group(self) do
          if @attributes
            pp.seplist(attribute_names, proc { pp.text "," }) do |attr|
              pp.breakable " "
              pp.group(1) do
                pp.text attr
                pp.text ":"
                pp.breakable
                pp.text format_attribute_for_inspect(attr)
              end
            end
          else
            pp.breakable " "
            pp.text "not initialized"
          end
        end
      end
    end

    private

    # @private
    def with_inspect_recursion_guard(on_recursion)
      inspecting = (Thread.current[INSPECTING_KEY] ||= Set.new)
      return on_recursion.call unless inspecting.add?(object_id)

      begin
        yield
      ensure
        inspecting.delete(object_id)
        Thread.current[INSPECTING_KEY] = nil if inspecting.empty?
      end
    end

    # @private
    def format_attribute_for_inspect(name)
      value =
        begin
          public_send(name)
        rescue Module::DelegationError, ActiveModel::MissingAttributeError
          return "not available"
        end
      format_for_inspect(name, value)
    end

    # @private
    def format_for_inspect(name, value)
      return value.inspect if value.nil?

      inspected_value =
        if value.is_a?(String) && value.length > 50
          "#{value[0, 50]}...".inspect
        elsif value.is_a?(Date) || value.is_a?(Time)
          %("#{value.to_fs(:inspect)}")
        else
          value.inspect
        end

      self.class.inspection_filter.filter_param(name, inspected_value)
    end
  end
end
