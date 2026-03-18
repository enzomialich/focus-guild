defmodule FocusGuild.Repo.Migrations.CreateRooms do
  use Ecto.Migration

  def change do
    create table(:rooms) do
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :max_members, :integer, default: 10

      timestamps(type: :utc_datetime)
    end

    create unique_index(:rooms, [:slug])
  end
end
