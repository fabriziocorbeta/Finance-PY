# frozen_string_literal: true

class FinancialScopesController < ApplicationController
  VALID_SCOPES = %w[all personal business].freeze

  def update
    scope_param = (params[:scope].presence || params[:financial_scope]).to_s

    if Current.family&.business_mode_enabled? && VALID_SCOPES.include?(scope_param)
      session[:financial_scope] = scope_param
      Current.financial_scope = scope_param
    end

    redirect_back fallback_location: root_path
  end
end
