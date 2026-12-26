--!strict
-- PetsConfig.luau
-- 14 collectible companions across 6 rarities with balanced, non-P2W Energy bonuses.

local PetsConfig = {
	AdoptCostEnergy = 75,
	MaxEquippedSlots = 3,

	RarityWeights = {
		{ Rarity = "Common", Weight = 46, Color = Color3.fromHex("#9AA7C7") },
		{ Rarity = "Uncommon", Weight = 26, Color = Color3.fromHex("#3AF2C6") },
		{ Rarity = "Rare", Weight = 15, Color = Color3.fromHex("#3D7BFF") },
		{ Rarity = "Epic", Weight = 8, Color = Color3.fromHex("#8A5CFF") },
		{ Rarity = "Legendary", Weight = 4, Color = Color3.fromHex("#FFD166") },
		{ Rarity = "Mythic", Weight = 1, Color = Color3.fromHex("#FF4FA3") },
	},

	Pets = {
		-- Common (46%)
		{ Id = "CrystalBunny", Name = "Crystal Bunny", Rarity = "Common", Color = Color3.fromHex("#45E4FF"), BonusPct = 3, Archetype = "Bunny" },
		{ Id = "TinySpark", Name = "Tiny Spark", Rarity = "Common", Color = Color3.fromHex("#FFD166"), BonusPct = 3, Archetype = "Orb" },
		{ Id = "NeonCat", Name = "Neon Cat", Rarity = "Common", Color = Color3.fromHex("#FF4FA3"), BonusPct = 4, Archetype = "Cat" },

		-- Uncommon (26%)
		{ Id = "ElectricFox", Name = "Electric Fox", Rarity = "Uncommon", Color = Color3.fromHex("#45E4FF"), BonusPct = 6, Archetype = "Fox" },
		{ Id = "CloudCub", Name = "Cloud Cub", Rarity = "Uncommon", Color = Color3.fromHex("#B8E6FF"), BonusPct = 6, Archetype = "Orb" },
		{ Id = "LavaGecko", Name = "Lava Gecko", Rarity = "Uncommon", Color = Color3.fromHex("#FF6B6B"), BonusPct = 7, Archetype = "Dragon" },

		-- Rare (15%)
		{ Id = "ShadowWolf", Name = "Shadow Wolf", Rarity = "Rare", Color = Color3.fromHex("#8A5CFF"), BonusPct = 9, Archetype = "Fox" },
		{ Id = "CyberDragon", Name = "Cyber Dragon", Rarity = "Rare", Color = Color3.fromHex("#FF4FA3"), BonusPct = 10, Archetype = "Dragon" },
		{ Id = "FrostOwl", Name = "Frost Owl", Rarity = "Rare", Color = Color3.fromHex("#9FE8FF"), BonusPct = 9, Archetype = "Winged" },

		-- Epic (8%)
		{ Id = "GalaxyPhoenix", Name = "Galaxy Phoenix", Rarity = "Epic", Color = Color3.fromHex("#8A5CFF"), BonusPct = 12, Archetype = "Winged" },
		{ Id = "CrystalDragon", Name = "Crystal Dragon", Rarity = "Epic", Color = Color3.fromHex("#45E4FF"), BonusPct = 13, Archetype = "Dragon" },

		-- Legendary (4%)
		{ Id = "CelestialDragon", Name = "Celestial Dragon", Rarity = "Legendary", Color = Color3.fromHex("#FFD166"), BonusPct = 15, Archetype = "Dragon" },
		{ Id = "VoidPhoenix", Name = "Void Phoenix", Rarity = "Legendary", Color = Color3.fromHex("#FF4FA3"), BonusPct = 16, Archetype = "Winged" },

		-- Mythic (1%)
		{ Id = "AncientRelicGuardian", Name = "Ancient Relic Guardian", Rarity = "Mythic", Color = Color3.fromHex("#3AF2C6"), BonusPct = 18, Archetype = "Guardian" },
	},
}

return table.freeze(PetsConfig)
