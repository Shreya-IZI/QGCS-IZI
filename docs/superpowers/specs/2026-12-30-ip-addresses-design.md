# IP Addresses page

Settings, tab "IP Addresses": every address of a device, computer or server the app connects to, in one list.

- `custom/src/AddressBook.{h,cc}` reads, checks and writes the addresses. They stay in the settings that the rest of the
  app already uses, so other pages keep working. A new address is one more `add(...)` in `_build()`.
- `custom/ui/AddressSettings.qml` shows them. Each row is tested and saved on its own; Reset only fills in the default.
- Text of numbers and dots must be a complete IP address. It is never taken for a computer name.
- "Camera" is the host of the main video address. Changing it moves all four video addresses and the camera control;
  ports and paths stay. Feeds with another host are pointed out and corrected only when asked.
- A changed drone link is saved and, if open, reopened.
- Drone, camera and crew station addresses are fixed while any drone is armed.
- Fleet and VisionLink servers need https unless they run on this computer. `QGC_FLEET_API_URL` still comes first; a
  saved fleet server is used from the next start.
- Test sends a ping, or opens and closes a TCP connection for video and servers. An open drone link is not tested,
  since some radios accept one connection only.
- Export writes JSON without passwords. Import shows every change before it is used, and refuses the whole file if one
  address is wrong.
- Internet services (weather, airspace, map tiles) are not in the list.
- The tether station's address is now remembered (tethered product only).
