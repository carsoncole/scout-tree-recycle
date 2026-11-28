class RemoveUnusedRouteColumns < ActiveRecord::Migration[8.1]
  def change
    remove_column :routes, :distance, :decimal
    remove_column :routes, :distance_to_zone, :decimal
  end
end
