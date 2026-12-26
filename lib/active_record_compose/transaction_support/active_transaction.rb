# frozen_string_literal: true

module ActiveRecordCompose
  module TransactionSupport
    # @private
    # steep:ignore:start

    # In older versions, the ActiveRecord::Transaction object is not passed to the block argument of #transaction.
    # So instead, we define a transaction object that can be evaluated equivalently.
    # This follow-up will no longer be necessary when support for Rails 7.1 is dropped.
    #
    class ActiveTransaction
      # Lightweight per-transaction callback record for Rails 7.1's `add_transaction_record`.
      # Held by ActiveTransaction so WeakMap enrollment does not collect it while tracked,
      # while keeping default object identity so multiple models or savepoints do not collide.
      class CallbackRecord
        def initialize(before_commit:, after_commit:, after_rollback:)
          @before_commit = before_commit
          @after_commit = after_commit
          @after_rollback = after_rollback
        end

        def trigger_transactional_callbacks? = true

        def before_committed!
          @before_commit.call
        end

        def committed!(should_run_callbacks: true)
          @after_commit.call(should_run_callbacks)
        end

        def rolledback!(force_restore_state: false, should_run_callbacks: true)
          @after_rollback.call(should_run_callbacks)
        end
      end

      def initialize(transaction)
        @real_transaction = transaction
        @callback_record = nil
      end

      attr_reader :real_transaction

      def open? = !closed?

      def closed? = !!real_transaction&.state&.finalized?

      def build_callback_record(before_commit:, after_commit:, after_rollback:)
        @callback_record = CallbackRecord.new(
          before_commit:,
          after_commit:,
          after_rollback:
        )
      end

      def ==(other)
        return true if equal?(other)
        return false unless self.class == other.class

        real_transaction == other.real_transaction
      end

      def eql?(other)
        return true if equal?(other)
        return false unless self.class == other.class

        real_transaction.eql?(other.real_transaction)
      end

      def hash = real_transaction.hash
    end

    # steep:ignore:end
  end
end
