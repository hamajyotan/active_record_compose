# frozen_string_literal: true

require "set"

module ActiveRecordCompose
  module TransactionSupport
    # @private
    class TransactionCoordinator
      def add_transaction(active_transaction)
        !transactions.add?(active_transaction).nil?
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
          return unless transactions.delete?(active_transaction)
          return unless transactions.empty?
        else
          return unless all_finished?
        end

        with_transaction_cleanup { yield }
      end

      private

      def with_transaction_cleanup
        yield
      ensure
        transactions.reject! { _1.closed? }
        @before_commit_dispatched = false if transactions.empty?
      end

      def final_transaction? = transactions.any? && transactions.count { !_1.closed? } <= 1

      def all_finished? = transactions.any? && transactions.all? { _1.closed? }

      def transactions = @transactions ||= Set.new
    end
  end
end
