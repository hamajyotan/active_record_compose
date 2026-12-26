# frozen_string_literal: true

require "active_support/core_ext/module"
require_relative "exceptions"
require_relative "transaction_support/active_transaction"
require_relative "transaction_support/transaction_coordinator"

module ActiveRecordCompose
  module TransactionSupport
    extend ActiveSupport::Concern

    included do
      define_callbacks :commit, :rollback, :before_commit, scope: [ :kind, :name ]
    end

    # steep:ignore:start

    class_methods do
      if ActiveRecord.version >= Gem::Version.new("7.2")
        # @private
        # @deprecated
        def with_connection(...)
          ActiveRecordCompose.deprecator.deprecation_warning(:with_connection, "Use `ActiveRecord::Base.with_connection` instead.")
          ActiveRecord::Base.with_connection(...)
        end

        # @private
        # @deprecated
        def lease_connection(...)
          ActiveRecordCompose.deprecator.deprecation_warning(:lease_connection, "Use `ActiveRecord::Base.lease_connection` instead.")
          ActiveRecord::Base.lease_connection(...)
        end
      end

      # @private
      # @deprecated
      def connection(...)
        ActiveRecordCompose.deprecator.deprecation_warning(:connection, "Use `ActiveRecord::Base.connection` instead.")
        ActiveRecord::Base.connection(...)
      end
    end

    # steep:ignore:end

    # steep:ignore:start

    class_methods do
      # @private
      def before_commit(*args, &block)
        set_options_for_callbacks!(:before, args)
        set_callback(:before_commit, :before, *args, &block)
      end

      # Registers a block to be called after the transaction is fully committed.
      #
      def after_commit(*args, &block)
        set_options_for_callbacks!(:after, args)
        set_callback(:commit, :after, *args, &block)
      end

      # Registers a block to be called after the transaction is rolled back.
      #
      def after_rollback(*args, &block)
        set_options_for_callbacks!(:after, args)
        set_callback(:rollback, :after, *args, &block)
      end

      private

      # @private
      def enforced_prepend_option(position, options)
        if position == :after && ActiveRecord.run_after_transaction_callbacks_in_order_defined
          { prepend: !options[:prepend] }
        else
          {}
        end
      end

      # @private
      def set_options_for_callbacks!(position, args, enforced_options = {})
        options = args.extract_options!
        enforced_options = enforced_options.merge(enforced_prepend_option(position, options))
        args << options.merge(enforced_options)
      end
    end

    # steep:ignore:end

    concerning :SupportForActiveRecordConnectionAdaptersTransaction do
      # @private
      def trigger_transactional_callbacks? = true

      # @private
      def before_committed!
        transaction_coordinator.on_before_comitted { _run_before_commit_callbacks }
      end

      # @private
      def committed!(should_run_callbacks: true)
        run_after_transaction_callbacks(nil, rolled_back: false, should_run_callbacks:)
      end

      # @private
      def rolledback!(force_restore_state: false, should_run_callbacks: true)
        run_after_transaction_callbacks(nil, rolled_back: true, should_run_callbacks:)
      end
    end

    # @private
    def freeze
      transaction_coordinator
      super
    end

    # @private
    # A duplicated model must not share the transaction coordinator with the original.
    def initialize_dup(other)
      @transaction_coordinator = nil # steep:ignore
      super
    end

    def save(**options) = with_transaction_returning_status { super }

    def save!(**options) = with_transaction_returning_status { super } || raise_on_save_error

    def update(attributes) = with_transaction_returning_status(track_group: false) { super } # steep:ignore

    def update!(attributes) = with_transaction_returning_status(track_group: false) { super } || raise_on_save_error # steep:ignore

    # @private
    # Intentionally traverses all registered models without evaluating `:if` options.
    # Evaluating `:if` here would increase the number of times user-defined conditions
    # are invoked, and could omit a needed transaction if a `before_save` callback
    # changes state such that `:if` becomes truthy before `save_models` runs.
    # Opening an extra transaction for an excluded model is accepted in favor of safety.
    def connection_pools(visited = [])
      raise CircularReferenceDetected if visited.include?(object_id)

      root = visited.empty?
      visited += [ object_id ]
      pools =
        models.compact.flat_map do |model|
          if model.is_a?(ActiveRecordCompose::TransactionSupport)
            model.connection_pools(visited)
          elsif model.is_a?(ActiveRecord::Base)
            model.class.connection_pool
          else
            [] # : Array[ActiveRecord::ConnectionAdapters::ConnectionPool]
          end
        end
      pools << default_ar_class.connection_pool if root && pools.blank?
      pools.uniq
    end

    private

    # @private
    def save_models(bang:, **options)
      transaction_coordinator.mark_persistence_attempted!
      super # steep:ignore
    end

    # @private
    def with_transaction_returning_status(track_group: true, &block)
      transaction_coordinator.with_persistence_tracking do
        save_group = track_group ? transaction_coordinator.start_group : nil

        procs = connection_pools.inject(block) do |inner_proc, pool|
          -> do
            pool.with_connection do |connection|
              with_pool_transaction_isolation_level(connection) do
                ensure_finalize = !connection.transaction_open?

                connection.transaction do |tran|
                  internal_transaction = connection.current_transaction
                  callback_owner = resolve_callback_owner(connection, internal_transaction)
                  tran ||= ActiveTransaction.new(internal_transaction) # steep:ignore
                  added = transaction_coordinator.add_transaction(
                    tran,
                    callback_owner.object_id,
                    state: internal_transaction.state,
                    callback_owner_state: callback_owner.state
                  )
                  succeeded = false

                  begin
                    result =
                      if save_group
                        inner_proc.call
                      else
                        transaction_coordinator.with_enclosing_transaction(tran) { inner_proc.call }
                      end
                    raise ActiveRecord::Rollback unless result

                    succeeded = true
                    result
                  ensure
                    if succeeded || transaction_coordinator.persistence_attempted?
                      if save_group
                        save_group.mark_failed unless succeeded
                        transaction_coordinator.record_group_transaction(save_group, tran)
                      end
                      register_transaction_callbacks(connection, tran, ensure_finalize, added:)
                    elsif added
                      transaction_coordinator.delete_transaction(tran)
                    end
                  end
                end
              end
            end
          end
        end
        procs.call || false
      end
    end

    # @private
    def register_transaction_callbacks(connection, tran, ensure_finalize, added:)
      return unless added

      current_transaction = connection.current_transaction
      if current_transaction.respond_to?(:before_commit)
        current_transaction.before_commit { before_committed! }
        current_transaction.after_commit { run_after_transaction_callbacks(tran, rolled_back: false) }
        current_transaction.after_rollback { run_after_transaction_callbacks(tran, rolled_back: true) }
      else
        record = build_legacy_transaction_callback_record(tran)
        connection.add_transaction_record(record, ensure_finalize || has_transactional_callbacks?)
      end
    end

    # @private
    def run_after_transaction_callbacks(tran, rolled_back:, should_run_callbacks: true)
      transaction_coordinator.on_after_transaction(tran, rolled_back:) do |outcome|
        next unless should_run_callbacks

        if outcome == :commit
          _run_commit_callbacks
        else
          _run_rollback_callbacks
        end
      end
    end

    # @private
    # steep:ignore:start
    def build_legacy_transaction_callback_record(tran)
      tran.build_callback_record(
        before_commit: -> { before_committed! },
        after_commit: ->(should_run_callbacks) {
          run_after_transaction_callbacks(tran, rolled_back: false, should_run_callbacks:)
        },
        after_rollback: ->(should_run_callbacks) {
          run_after_transaction_callbacks(tran, rolled_back: true, should_run_callbacks:)
        }
      )
    end
    # steep:ignore:end

    # @private
    def resolve_callback_owner(connection, internal_transaction)
      manager = connection.transaction_manager if connection.respond_to?(:transaction_manager)
      stack = manager.instance_variable_get(:@stack) if manager
      return internal_transaction unless stack.is_a?(Array)

      idx = stack.rindex(internal_transaction)
      return internal_transaction unless idx

      idx -= 1 while idx > 0 && stack[idx - 1].joinable?
      stack[idx]
    end

    # @private
    def transaction_coordinator = @transaction_coordinator ||= TransactionCoordinator.new

    # @private
    def default_ar_class = ActiveRecord::Base

    # @private
    def with_pool_transaction_isolation_level(connection, &block)
      if ActiveRecord.gem_version.release >= Gem::Version.new("8.1.0")
        isolation_level = ActiveRecord.default_transaction_isolation_level
        connection.pool.with_pool_transaction_isolation_level(isolation_level, connection.transaction_open?, &block)
      else
        block.call
      end
    end

    # @private
    def has_transactional_callbacks?
      _rollback_callbacks.present? || _commit_callbacks.present? || _before_commit_callbacks.present? # steep:ignore
    end
  end
end
