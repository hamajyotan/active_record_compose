# frozen_string_literal: true

require_relative "attributes/attribute_predicate"
require_relative "attributes/delegation"
require_relative "attributes/querying"
require_relative "exceptions"

module ActiveRecordCompose
  # Provides attribute-related functionality for use within ActiveRecordCompose::Model.
  #
  # This module allows you to define attributes on your composed model, including support
  # for query methods (e.g., `#attribute?`) and delegation of attributes to underlying
  # ActiveRecord instances via macros.
  #
  # For example, `.delegate_attribute` defines attribute accessors that delegate to
  # a specific model, similar to:
  #
  #     delegate :name, :name=, to: :account
  #
  # Additionally, delegated attributes are included in the composed model's `#attributes`
  # hash.
  #
  # @example
  #   class AccountRegistration < ActiveRecordCompose::Model
  #     def initialize(account, attributes = {})
  #       @account = account
  #       super(attributes)
  #       models.push(account)
  #     end
  #
  #     attribute :original_attribute, :string, default: "qux"
  #     delegate_attribute :name, to: :account
  #
  #     private
  #
  #     attr_reader :account
  #   end
  #
  #   account = Account.new
  #   account.name = "foo"
  #
  #   registration = AccountRegistration.new(account)
  #   registration.name         # => "foo" (delegated)
  #   registration.name?        # => true  (delegated attribute method + `?`)
  #
  #   registration.name = "bar" # => updates account.name
  #   account.name              # => "bar"
  #   account.name?             # => true
  #
  #   registration.attributes
  #   # => { "original_attribute" => "qux", "name" => "bar" }
  #
  module Attributes
    extend ActiveSupport::Concern
    include ActiveModel::Attributes

    included do
      # @type self: Class

      include Querying

      class_attribute :delegated_attributes, instance_writer: false
    end

    # steep:ignore:start

    class_methods do
      # Defines a model attribute and removes any conflicting delegated attribute
      # with the same name so that the later declaration takes precedence.
      #
      # @see ActiveModel::Attributes::ClassMethods#attribute
      def attribute(name, *args, **kwargs, &block)
        target = resolve_attribute_name(name).to_sym
        delegations, remaining = delegated_attributes.to_a.partition { _1.attribute == target }
        return super if delegations.empty?

        previous_delegated_attributes = delegated_attributes
        self.delegated_attributes = remaining
        begin
          result = super(target, *args, **kwargs, &block)
        rescue
          self.delegated_attributes = previous_delegated_attributes
          raise
        end
        inherited = superclass.respond_to?(:delegated_attributes) ? superclass.delegated_attributes.to_a : []
        delegations.each { _1.undefine_delegated_attribute(self) unless inherited.include?(_1) }
        result
      end

      # Provides a method of attribute access to the encapsulated model.
      #
      # It provides a way to access the attributes of the model it encompasses,
      # allowing transparent access as if it had those attributes itself.
      #
      # If an attribute with the same name was previously declared via
      # {.attribute} or {.delegate_attribute}, the later declaration takes precedence.
      #
      # @note Initialize delegation targets before calling `super` in `#initialize`,
      #   as `super(attributes)` may access delegated attributes immediately via `assign_attributes`.
      #
      # @param [Array<Symbol, String>] attributes
      #   attributes A variable-length list of attribute names to delegate.
      # @param [Symbol, String] to
      #   The target object to which attributes are delegated (keyword argument).
      # @param [Boolean] allow_nil
      #   allow_nil Whether to allow nil values. Defaults to false.
      # @example Basic usage
      #   delegate_attribute :name, :email, to: :profile
      # @example Allowing nil
      #   delegate_attribute :bio, to: :profile, allow_nil: true
      # @see Module#delegate for similar behavior in ActiveSupport
      def delegate_attribute(*attributes, to:, allow_nil: false)
        unless to.is_a?(Symbol) || to.is_a?(String)
          raise ArgumentError, "Expected :to option to be a Symbol or String, got #{to.class}"
        end
        if to.start_with?("@")
          raise ArgumentError, "Instance variables cannot be specified in delegate to. (#{to})"
        end

        delegations = attributes.map { Delegation.new(attribute: _1, to:, allow_nil:) }
        delegations.each { _1.define_delegated_attribute(self) }

        self.delegated_attributes = (delegated_attributes.to_a + delegations).reverse.uniq { _1.attribute }.reverse
        remove_generated_delegated_accessors(delegations.map(&:attribute))
      end

      # Returns a array of attribute name.
      # Attributes declared with {.delegate_attribute} are also merged.
      #
      # @see #attribute_names
      # @return [Array<String>] array of attribute name.
      def attribute_names
        delegated_names = delegated_attributes.to_a.map { _1.attribute_name }
        (super - delegated_names) + delegated_names
      end

      # Defines attribute methods for both plain and delegated attributes when called without arguments.
      #
      # @see ActiveModel::AttributeMethods::ClassMethods#define_attribute_methods
      def define_attribute_methods(*attr_names)
        attr_names = attribute_names if attr_names.empty?
        super(*attr_names)
        remove_generated_delegated_accessors(attr_names)
      end

      # @private
      def define_attribute_method(attr_name, ...)
        super
        remove_generated_delegated_accessors([ attr_name ])
      end

      private

      # @private
      def remove_generated_delegated_accessors(attr_names)
        return if delegated_attributes.blank?

        target_names = attr_names.flatten.map(&:to_sym)
        delegated_attributes.each do |delegation|
          next unless target_names.include?(delegation.attribute)

          delegation.undefine_delegated_attribute(generated_attribute_methods)
        end
      end
    end

    # steep:ignore:end

    # Returns a array of attribute name.
    # Attributes declared with {.delegate_attribute} are also merged.
    #
    #     class Foo < ActiveRecordCompose::Base
    #       def initialize(attributes = {})
    #         @account = Account.new
    #         super
    #       end
    #
    #       attribute :confirmation, :boolean, default: false   # plain attribute
    #       delegate_attribute :name, to: :account              # delegated attribute
    #
    #       private
    #
    #       attr_reader :account
    #     end
    #
    #     Foo.attribute_names                                   # Returns the merged state of plain and delegated attributes
    #     # => ["confirmation" ,"name"]
    #
    #     foo = Foo.new
    #     foo.attribute_names                                   # Similar behavior for instance method version
    #     # => ["confirmation", "name"]
    #
    # @see #attributes
    # @return [Array<String>] array of attribute name.
    def attribute_names
      _require_attributes_initialized do
        delegated_names = delegated_attributes.to_a.map { _1.attribute_name }
        (super - delegated_names) + delegated_names
      end
    end

    # Returns a hash with the attribute name as key and the attribute value as value.
    # Attributes declared with {.delegate_attribute} are also merged.
    #
    #     class Foo < ActiveRecordCompose::Base
    #       def initialize(attributes = {})
    #         @account = Account.new
    #         super
    #       end
    #
    #       attribute :confirmation, :boolean, default: false   # plain attribute
    #       delegate_attribute :name, to: :account              # delegated attribute
    #
    #       private
    #
    #       attr_reader :account
    #     end
    #
    #     foo = Foo.new
    #     foo.name = "Alice"
    #     foo.confirmation = true
    #
    #     foo.attributes                                        # Returns the merged state of plain and delegated attributes
    #     # => { "confirmation" => true, "name" => "Alice" }
    #
    # @return [Hash<String, Object>] hash with the attribute name as key and the attribute value as value.
    def attributes
      _require_attributes_initialized do
        delegated_names = delegated_attributes.to_a.map { _1.attribute_name }
        plain_names = @attributes.keys - delegated_names
        plain_names.to_h { [ _1, @attributes.fetch_value(_1) ] }.tap do |hash|
          delegated_attributes&.each do |delegation|
            hash[delegation.attribute_name] = public_send(delegation.attribute)
          end
        end
      end
    end

    private

    # @private
    def _write_attribute(...) = _require_attributes_initialized { super }

    # @private
    def attribute=(...)
      _write_attribute(...)
    end

    # @private
    def attribute(...) = _require_attributes_initialized { super }

    # @private
    #
    # Overrides `ActiveModel::AttributeMethods#attribute_method?`, which is used by
    # `method_missing` and `respond_to?`.
    # The original implementation builds the whole `#attributes` hash, which reads every
    # delegated attribute. This causes unnecessary reads and raises an error when
    # a delegation target of an unrelated attribute is nil.
    # Here we determine it by attribute name only, without reading any values.
    # As with the original implementation (via `#attributes`), it raises
    # `ActiveRecordCompose::UninitializedAttribute` if the attributes are not initialized.
    #
    def attribute_method?(attr_name)
      _require_attributes_initialized { @attributes.key?(attr_name) } ||
        delegated_attributes.to_a.any? { _1.attribute_name == attr_name }
    end

    # @private
    def _require_attributes_initialized
      unless @attributes
        raise ActiveRecordCompose::UninitializedAttribute.new(self)
      end

      yield
    end
  end
end
