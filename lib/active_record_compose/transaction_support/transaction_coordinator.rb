# frozen_string_literal: true

require "set"

module ActiveRecordCompose
  module TransactionSupport
    # @private
    class TransactionCoordinator
      # @private
      class TrackedTransaction
        attr_reader :callback_owner_id, :state

        def initialize(callback_owner_id:, state: nil, callback_owner_state: nil)
          @callback_owner_id = callback_owner_id
          @state = state
          @callback_owner_state = callback_owner_state
        end

        def rolled_back_or_invalidated?
          !!(@state&.rolledback? || @state&.invalidated?)
        end

        def dead?
          return true if rolled_back_or_invalidated?
          return !!@callback_owner_state.finalized? if @callback_owner_state

          false
        end
      end

      # @private
      class TransactionGroup
        def initialize
          @transactions = Set.new
          @states = Set.new
          @rolled_back = false
          @failed = false
        end

        def add(active_transaction, state = nil)
          @transactions.add(active_transaction)
          @states.add(state) if state
        end

        def include?(active_transaction)
          @transactions.include?(active_transaction)
        end

        def mark_rolled_back
          @rolled_back = true
        end

        def mark_failed
          @failed = true
        end

        def rolled_back?
          @rolled_back || @states.any? { _1.rolledback? || _1.invalidated? }
        end

        def committable?
          !@failed && !rolled_back?
        end
      end

      def start_group = TransactionGroup.new

      def with_persistence_tracking
        outermost = @persistence_attempted.nil?
        previous = @persistence_attempted
        @persistence_attempted = false
        begin
          yield
        ensure
          @persistence_attempted = outermost ? nil : (previous || @persistence_attempted)
        end
      end

      def mark_persistence_attempted!
        @persistence_attempted = true
      end

      def persistence_attempted? = !!@persistence_attempted

      def with_enclosing_transaction(active_transaction)
        enclosing_transactions.push(active_transaction)
        yield
      ensure
        enclosing_transactions.pop
      end

      def record_group_transaction(group, active_transaction)
        group.add(active_transaction, transactions[active_transaction]&.state)
        enclosing_transactions.each { group.add(_1, transactions[_1]&.state) }
        groups.add(group)
      end

      def add_transaction(active_transaction, callback_owner_id, state: nil, callback_owner_state: nil)
        prune_dead_transactions(cleanup: true)
        return false if transactions.key?(active_transaction)

        transactions[active_transaction] = TrackedTransaction.new(
          callback_owner_id:,
          state:,
          callback_owner_state:
        )
        true
      end

      def delete_transaction(active_transaction)
        transactions.delete(active_transaction)
      end

      # The before_commit callback is controlled so that
      # it runs just before the outermost transaction commits,
      # but not just before any inner transactions commit.
      #
      def on_before_comitted
        prune_dead_transactions(cleanup: true)
        return if @before_commit_dispatched
        return unless final_transaction?
        return unless any_committable_group?

        @before_commit_dispatched = true
        yield
      end

      # It processes after_commit/after_rollback only immediately
      # after all transactions are closed.
      #
      def on_after_transaction(active_transaction = nil, rolled_back: false)
        if active_transaction
          return unless transactions.key?(active_transaction)

          mark_groups_rolled_back(active_transaction) if rolled_back
          transactions.delete(active_transaction)
          prune_dead_transactions(cleanup: false)
          return unless transactions.empty?
        else
          return unless all_finished?
        end

        outcome = determine_outcome(rolled_back)
        cleanup_transactions
        yield(outcome) if outcome
      end

      private

      def prune_dead_transactions(cleanup:)
        return if transactions.empty?

        transactions.delete_if do |tran, entry|
          next false unless entry.dead?

          mark_groups_rolled_back(tran) if entry.rolled_back_or_invalidated?
          true
        end
        cleanup_transactions if cleanup && transactions.empty?
      end

      def mark_groups_rolled_back(active_transaction)
        groups.select { _1.include?(active_transaction) }.each { _1.mark_rolled_back }
      end

      def any_committable_group?
        groups.empty? || groups.any? { _1.committable? }
      end

      def determine_outcome(rolled_back)
        if groups.empty?
          rolled_back ? :rollback : :commit
        elsif groups.any? { _1.committable? }
          :commit
        elsif rolled_back || groups.any? { _1.rolled_back? }
          :rollback
        end
      end

      def cleanup_transactions
        transactions.reject! { |tran, _| tran.closed? }
        if transactions.empty?
          @before_commit_dispatched = false
          groups.clear
        end
      end

      def final_transaction? = transactions.any? && transactions.values.map(&:callback_owner_id).uniq.size <= 1

      def all_finished? = transactions.any? && transactions.keys.all? { _1.closed? }

      def transactions = @transactions ||= {}

      def groups = @groups ||= Set.new

      def enclosing_transactions = @enclosing_transactions ||= []
    end
  end
end
