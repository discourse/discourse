# frozen_string_literal: true

class AccessControlListPropagation < ActiveRecord::Base
  belongs_to :access_control_list
end

# == Schema Information
#
# Table name: access_control_list_propagations
#
#  id                     :bigint           not null, primary key
#  grantee_type           :string(5)        not null
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  access_control_list_id :bigint           not null
#  grantee_id             :bigint           not null
#
# Indexes
#
#  idx_acl_propagations_by_grant    (access_control_list_id,grantee_type,grantee_id) UNIQUE
#  idx_acl_propagations_by_grantee  (grantee_type,grantee_id)
#
# Foreign Keys
#
#  fk_rails_...  (access_control_list_id => access_control_lists.id) ON DELETE => cascade
#
