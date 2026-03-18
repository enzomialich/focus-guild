defmodule FocusGuild.Rooms.Room do
  use Ecto.Schema
  import Ecto.Changeset

  schema "rooms" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :max_members, :integer, default: 10

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(room, attrs) do
    room
    |> cast(attrs, [:name, :description, :max_members])
    |> validate_required([:name])
    |> validate_length(:name, min: 2, max: 60)
    |> validate_number(:max_members, greater_than: 0, less_than_or_equal_to: 50)
    |> generate_slug()
    |> unique_constraint(:slug)
  end

  defp generate_slug(changeset) do
    case get_change(changeset, :name) do
      nil ->
        changeset

      name ->
        slug =
          name
          |> String.downcase()
          |> String.replace(~r/[^a-z0-9\s-]/, "")
          |> String.replace(~r/[\s-]+/, "-")
          |> String.trim("-")

        put_change(changeset, :slug, slug)
    end
  end
end
