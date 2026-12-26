--!strict
-- ThemeConfig.luau
-- Single source of truth for NEON RELIC RUN: THE LOST DIMENSIONS visual palette.

local ThemeConfig = {
	Colors = {
		Background = Color3.fromHex("#05060B"),
		SecondaryBackground = Color3.fromHex("#0B0E18"),
		Panel = Color3.fromHex("#121628"),
		PanelElevated = Color3.fromHex("#1A203A"),
		Cyan = Color3.fromHex("#45E4FF"),
		Blue = Color3.fromHex("#3D7BFF"),
		Purple = Color3.fromHex("#8A5CFF"),
		Pink = Color3.fromHex("#FF4FA3"),
		Green = Color3.fromHex("#3AF2C6"),
		Coral = Color3.fromHex("#FF6B6B"),
		Gold = Color3.fromHex("#FFD166"),
		White = Color3.fromHex("#F2F6FF"),
		MutedText = Color3.fromHex("#9AA7C7"),
	},

	Transparency = {
		PanelGlass = 0.14,
		PanelBorder = 0.22,
		SubtleOverlay = 0.45,
	},

	CornerRadius = {
		Small = UDim.new(0, 8),
		Medium = UDim.new(0, 12),
		Large = UDim.new(0, 18),
		Pill = UDim.new(1, 0),
	},

	Fonts = {
		Heading = Enum.Font.GothamBold,
		Body = Enum.Font.GothamMedium,
		Mono = Enum.Font.RobotoMono,
	},
}

return table.freeze(ThemeConfig)

