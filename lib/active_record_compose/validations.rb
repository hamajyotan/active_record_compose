# frozen_string_literal: true

require_relative "composed_collection"
require_relative "exceptions"

module ActiveRecordCompose
  using ComposedCollection::PackagePrivate

  module Validations
    extend ActiveSupport::Concern
    include ActiveModel::Validations::Callbacks

    included do
      validate :validate_models
    end

    def save(**options)
      perform_validations(options) ? super : false
    end

    def save!(**options)
      perform_validations(options) ? super : raise_validation_error
    end

    # Runs all the validations and returns the result as true or false.
    #
    # @param context Validation context.
    # @return [Boolean] true on success, false on failure.
    def valid?(context = nil)
      context_for_override_validation.with_override(context) do
        output = super
        errors.empty? && output && !context_for_override_validation.inner_model_invalid?
      end
    end

    # Alias for {#valid?}.
    #
    # @see #valid? Validation context.
    # @param context Validation context.
    # @return [Boolean] true on success, false on failure.
    def validate(...) = valid?(...)

    # @private
    def freeze
      context_for_override_validation
      super
    end

    # @!method validate!(context = nil)
    #   @see #valid?
    #   Runs all the validations within the specified context.
    #   no errors are found, raises `ActiveRecord::RecordInvalid` otherwise.
    #   @param context Validation context.
    #   @raise ActiveRecord::RecordInvalid

    # @!method errors
    #   Returns the `ActiveModel::Errors` object that holds all information about attribute error messages.
    #
    #   The `ActiveModel::Base` implementation itself,
    #   but also aggregates error information for objects stored in {ActiveRecordCompose::Model#models} when validation is performed.
    #
    #       class Account < ActiveRecord::Base
    #         validates :name, :email, presence: true
    #       end
    #
    #       class AccountRegistration < ActiveRecordCompose::Model
    #         def initialize(attributes = {})
    #           @account = Account.new
    #           super(attributes)
    #           models << account
    #         end
    #
    #         attribute :confirmation, :boolean, default: false
    #         validates :confirmation, presence: true
    #
    #         private
    #
    #         attr_reader :account
    #       end
    #
    #       registration = AccountRegistration
    #       registration.valid?
    #       #=> false
    #
    #       # In addition to the model's own validation error information (`confirmation`), also aggregates
    #       # error information for objects stored in `account` (`name`, `email`) when validation is performed.
    #
    #       registration.errors.map { _1.attribute }  #=> [:name, :email, :confirmation]
    #
    #   @return [ActiveModel::Errors]

    # @private
    def detect_circular_reference(targets = [])
      raise CircularReferenceDetected if targets.include?(object_id)

      targets += [ object_id ]
      # steep:ignore:start
      models.select { _1.respond_to?(:detect_circular_reference) }.each do |m|
        m.detect_circular_reference(targets)
      end
      # steep:ignore:end
    end

    private

    # @private
    def validate_models
      detect_circular_reference

      context = override_validation_context
      models.__wrapped_models.lazy.select { _1.invalid?(context) }.each do |model|
        context_for_override_validation.mark_inner_model_invalid!
        errors.merge!(model)
      end
    end

    # @private
    def perform_validations(options)
      options[:validate] == false || valid?(options[:context])
    end

    # @private
    def raise_validation_error = raise ActiveRecord::RecordInvalid, self

    # @private
    def context_for_override_validation
      @context_for_override_validation ||= OverrideValidationContext.new
    end

    # @private
    def override_validation_context = context_for_override_validation.context

    # @private
    class OverrideValidationContext
      attr_reader :context

      def with_override(context)
        @context, original_context = context, @context
        @inner_model_invalid, original_invalid = false, @inner_model_invalid
        yield
      ensure
        @context = original_context # steep:ignore
        @inner_model_invalid = original_invalid # steep:ignore
      end

      def mark_inner_model_invalid!
        @inner_model_invalid = true
      end

      def inner_model_invalid? = !!@inner_model_invalid
    end
    private_constant :OverrideValidationContext
  end
end
