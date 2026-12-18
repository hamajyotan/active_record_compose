# frozen_string_literal: true

module ActiveRecordCompose
  module TransactionSupport
    # @private
    class TransactionCoordinator
      def add_transaction(active_transaction, connection_id)
        return false if transactions.key?(active_transaction)

        transactions[active_transaction] = connection_id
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
        return if @before_commit_dispatched
        return unless final_transaction?

        @before_commit_dispatched = true
        yield
      end

      # It processes after_commit/after_rollback only immediately
      # after all transactions are closed.
      #
      def on_after_transaction(active_transaction = nil)
        if active_transaction
          return unless transactions.key?(active_transaction)

          transactions.delete(active_transaction)
          return unless transactions.empty?
        else
          return unless all_finished?
        end

        cleanup_transactions
        yield
      end

      private

      def cleanup_transactions
        transactions.reject! { |tran, _| tran.closed? }
        @before_commit_dispatched = false if transactions.empty?
      end

      def final_transaction? = transactions.any? && transactions.values.uniq.size <= 1

      def all_finished? = transactions.any? && transactions.keys.all? { _1.closed? }

      def transactions = @transactions ||= {}
    end
  end
end
