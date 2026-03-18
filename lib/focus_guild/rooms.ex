defmodule FocusGuild.Rooms do
  @moduledoc """
  Context for managing Guild Rooms.
  """
  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  import Ecto.Query
  alias FocusGuild.Repo
  alias FocusGuild.Rooms.Room

  def list_rooms do
    Tracer.with_span "rooms.list" do
      rooms =
        Room
        |> order_by(desc: :inserted_at)
        |> Repo.all()

      Tracer.set_attributes(%{
        "rooms.count" => length(rooms)
      })

      Logger.info("Listed rooms", module: __MODULE__, count: length(rooms))

      rooms
    end
  end

  def get_room!(id) do
    Tracer.with_span "rooms.get", attributes: %{"room.id" => id} do
      Repo.get!(Room, id)
    end
  end

  def get_room_by_slug!(slug) do
    Tracer.with_span "rooms.get_by_slug", attributes: %{"room.slug" => slug} do
      room = Repo.get_by!(Room, slug: slug)

      Tracer.set_attributes(%{
        "room.id" => room.id,
        "room.name" => room.name,
        "room.max_members" => room.max_members
      })

      Logger.info("Room fetched by slug",
        module: __MODULE__,
        room_id: room.id,
        slug: slug
      )

      room
    end
  end

  def create_room(attrs, opts \\ []) do
    Tracer.with_span "rooms.create" do
      created_by = Keyword.get(opts, :created_by)

      Logger.info("Room creation attempt",
        module: __MODULE__,
        name: attrs["name"] || attrs[:name],
        created_by: created_by && created_by.username
      )

      result =
        %Room{}
        |> Room.changeset(attrs)
        |> Repo.insert()
        |> tap(fn
          {:ok, room} -> broadcast(:room_created, room)
          _ -> :ok
        end)

      case result do
        {:ok, room} ->
          span_attrs = %{
            "room.id" => room.id,
            "room.name" => room.name,
            "room.slug" => room.slug,
            "room.max_members" => room.max_members
          }

          span_attrs =
            if created_by do
              Map.merge(span_attrs, %{
                "room.created_by.user_id" => created_by.id,
                "room.created_by.username" => created_by.username,
                "room.created_by.email" => created_by.email
              })
            else
              span_attrs
            end

          Tracer.set_attributes(span_attrs)

          Logger.info("Room created successfully",
            module: __MODULE__,
            room_id: room.id,
            room_name: room.name,
            room_description: room.description,
            room_slug: room.slug,
            room_max_members: room.max_members,
            created_by_user_id: created_by && created_by.id,
            created_by_username: created_by && created_by.username,
            created_by_email: created_by && created_by.email
          )

        {:error, changeset} ->
          Tracer.set_attributes(%{"rooms.create.success" => false})

          Logger.warning("Room creation failed",
            module: __MODULE__,
            errors: inspect(changeset.errors)
          )
      end

      result
    end
  end

  def change_room(%Room{} = room, attrs \\ %{}) do
    Room.changeset(room, attrs)
  end

  def delete_room(%Room{} = room) do
    Tracer.with_span "rooms.delete", attributes: %{"room.id" => room.id, "room.name" => room.name} do
      Logger.info("Room deleted",
        module: __MODULE__,
        room_id: room.id,
        room_name: room.name
      )

      Repo.delete(room)
    end
  end

  defp broadcast(event, room) do
    Phoenix.PubSub.broadcast(FocusGuild.PubSub, "rooms:lobby", {event, room})
  end
end
