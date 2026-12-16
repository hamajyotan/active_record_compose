# frozen_string_literal: true

require "set"
require_relative "wrapped_model"

module ActiveRecordCompose
  using WrappedModel::PackagePrivate

  # Object obtained by {ActiveRecordCompose::Model#models}.
  #
  # It functions as a collection that contains the object to be saved.
  class ComposedCollection
    include Enumerable

    def initialize(owner)
      @owner = owner
      @models = Set.new
    end

    # Enumerates model objects.
    #
    # @yieldparam [Object] model model instance
    # @return [Enumerator] when not block given.
    # @return [self] when block given, returns itself.
    def each
      return enum_for(:each) unless block_given?

      models.each { yield _1.__raw_model }
      self
    end

    # Appends model to collection.
    #
    # @param model [Object] model instance
    # @return [self] returns itself.
    def <<(model)
      models << wrap(model, destroy: false)
      self
    end

    # Appends model to collection.
    #
    # @example Using `:destroy` and `:if` options
    #   models.push(profile, destroy: true)
    #   models.push(profile, destroy: :blank_profile?)
    #   models.push(profile, destroy: -> { blank_profile? })
    #   models.push(profile, destroy: ->(m) { m.persisted? && blank_profile? })
    #   models.push(operation_log, if: :output_log?)
    #   models.push(operation_log, if: -> { output_log? })
    #   models.push(operation_log, if: ->(m) { m.changed? })
    #
    # @param model [Object] model instance
    # @param destroy [Boolean, Proc, Symbol] Controls whether the model should be destroyed.
    #   - Boolean: if `true`, the model will be destroyed.
    #   - Proc: accepts 0 arguments or 1 argument (the target model); the model will be destroyed if it returns a truthy value.
    #   - Symbol: sends the symbol as a method to `owner`; if the result is truthy, the model will be destroyed.
    # @param if [Proc, Symbol, nil] Controls conditional inclusion in renewal.
    #   - Proc: accepts 0 arguments or 1 argument (the target model); if it returns a falsy value, the model is excluded.
    #   - Symbol: sends the symbol as a method to `owner`; if the result is falsy, the model is excluded.
    # @return [self] returns itself.
    def push(model, destroy: false, if: nil)
      models << wrap(model, destroy:, if:)
      self
    end

    # Returns true if the element exists.
    #
    # @return [Boolean] Returns true if the element exists
    def empty? = models.empty?

    # Set to empty.
    #
    # @return [self] returns itself.
    def clear
      models.clear
      self
    end

    # Removes the specified model from the collection.
    # Returns nil if the deletion fails, self if it succeeds.
    #
    # The specified model instance will be deleted regardless of the options used when it was added.
    #
    # @example
    #   model_a = Model.new
    #   model_b = Model.new
    #
    #   collection.push(model_a, destroy: true)
    #   collection.push(model_b)
    #   collection.push(model_a, destroy: false)
    #   collection.count  #=> 3
    #
    #   collection.delete(model_a)
    #   collection.count  #=> 1
    #
    # @param model [Object] model instance
    # @return [self] Successful deletion
    # @return [nil] If deletion fails
    def delete(model)
      matched = models.select { _1.__raw_model.equal?(model) }
      return nil if matched.blank?

      matched.each { models.delete(_1) }
      self
    end

    private

    # @private
    attr_reader :owner, :models

    # @private
    def wrap(model, destroy: false, if: nil)
      if destroy.is_a?(Symbol)
        destroy = symbol_proc_map[destroy]
      end

      if_option = binding.local_variable_get(:if)
      case if_option
      when nil, Proc
        # valid
      when Symbol
        if_option = symbol_proc_map[if_option]
      else
        raise ArgumentError, "Expected :if option to be a Symbol, Proc, or nil, got #{if_option.class}"
      end

      ActiveRecordCompose::WrappedModel.new(model, destroy:, if: if_option)
    end

    # @private
    def symbol_proc_map
      @symbol_proc_map ||=
        Hash.new do |h, k|
          h[k] = -> { owner.__send__(k) } # steep:ignore
        end
    end

    def instance_variables_to_inspect = %i[@owner @models]

    # @private
    module PackagePrivate
      refine ComposedCollection do
        # Returns array of wrapped model instance.
        #
        # @private
        # @return [Array[WrappedModel]] array of wrapped model instance.
        def __wrapped_models
          models.select { _1.__raw_model }.reject { _1.ignore? }.uniq { [ _1.__raw_model.object_id, !!_1.destroy_context? ] }
        end
      end
    end
  end
end
