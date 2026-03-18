alias FocusGuild.Repo
alias FocusGuild.Rooms.Room

rooms = [
  %{name: "Deep Work Den", description: "For uninterrupted deep focus sessions.", max_members: 8},
  %{name: "Morning Grinders", description: "Early birds get the worm. Start your day strong.", max_members: 12},
  %{name: "Night Owls", description: "Late-night productivity for the dedicated.", max_members: 6}
]

for attrs <- rooms do
  %Room{}
  |> Room.changeset(attrs)
  |> Repo.insert(on_conflict: :nothing, conflict_target: :slug)
  |> case do
    {:ok, room} -> IO.puts("Seeded room: #{room.name}")
    {:error, changeset} -> IO.inspect(changeset.errors, label: "Skipped")
  end
end
