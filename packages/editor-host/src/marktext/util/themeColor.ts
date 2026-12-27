import darkTheme from '../themes/dark.theme.css?inline'
import graphiteTheme from '../themes/graphite.theme.css?inline'
import materialDarkTheme from '../themes/material-dark.theme.css?inline'
import oneDarkTheme from '../themes/one-dark.theme.css?inline'
import ulyssesTheme from '../themes/ulysses.theme.css?inline'

import draculaTheme from '../themes/dracula.theme.css?inline'
import nordTheme from '../themes/nord.theme.css?inline'
import catppuccinMochaTheme from '../themes/catppuccin-mocha.theme.css?inline'
import gruvboxDarkTheme from '../themes/gruvbox-dark.theme.css?inline'
import tokyoNightTheme from '../themes/tokyo-night.theme.css?inline'
import tokyoNightStormTheme from '../themes/tokyo-night-storm.theme.css?inline'
import solarizedDarkTheme from '../themes/solarized-dark.theme.css?inline'
import ayuDarkTheme from '../themes/ayu-dark.theme.css?inline'
import ayuMirageTheme from '../themes/ayu-mirage.theme.css?inline'
import everforestDarkTheme from '../themes/everforest-dark.theme.css?inline'
import rosePineTheme from '../themes/rose-pine.theme.css?inline'
import rosePineMoonTheme from '../themes/rose-pine-moon.theme.css?inline'
import monokaiProTheme from '../themes/monokai-pro.theme.css?inline'
import synthwave84Theme from '../themes/synthwave-84.theme.css?inline'
import horizonDarkTheme from '../themes/horizon-dark.theme.css?inline'
import palenightTheme from '../themes/palenight.theme.css?inline'
import oxocarbonDarkTheme from '../themes/oxocarbon-dark.theme.css?inline'
import kanagawaTheme from '../themes/kanagawa.theme.css?inline'
import nightfoxTheme from '../themes/nightfox.theme.css?inline'
import cyberdreamTheme from '../themes/cyberdream.theme.css?inline'

import catppuccinLatteTheme from '../themes/catppuccin-latte.theme.css?inline'
import gruvboxLightTheme from '../themes/gruvbox-light.theme.css?inline'
import tokyoNightLightTheme from '../themes/tokyo-night-light.theme.css?inline'
import solarizedLightTheme from '../themes/solarized-light.theme.css?inline'
import ayuLightTheme from '../themes/ayu-light.theme.css?inline'
import everforestLightTheme from '../themes/everforest-light.theme.css?inline'
import rosePineDawnTheme from '../themes/rose-pine-dawn.theme.css?inline'

import darkPrismTheme from '../themes/prismjs/dark.theme.css?inline'
import oneDarkPrismTheme from '../themes/prismjs/one-dark.theme.css?inline'
import draculaPrismTheme from '../themes/prismjs/dracula.theme.css?inline'
import nordPrismTheme from '../themes/prismjs/nord.theme.css?inline'
import catppuccinMochaPrismTheme from '../themes/prismjs/catppuccin-mocha.theme.css?inline'
import catppuccinLattePrismTheme from '../themes/prismjs/catppuccin-latte.theme.css?inline'
import gruvboxDarkPrismTheme from '../themes/prismjs/gruvbox-dark.theme.css?inline'
import gruvboxLightPrismTheme from '../themes/prismjs/gruvbox-light.theme.css?inline'
import tokyoNightPrismTheme from '../themes/prismjs/tokyo-night.theme.css?inline'
import tokyoNightStormPrismTheme from '../themes/prismjs/tokyo-night-storm.theme.css?inline'
import tokyoNightLightPrismTheme from '../themes/prismjs/tokyo-night-light.theme.css?inline'
import rosePinePrismTheme from '../themes/prismjs/rose-pine.theme.css?inline'
import rosePineMoonPrismTheme from '../themes/prismjs/rose-pine-moon.theme.css?inline'
import rosePineDawnPrismTheme from '../themes/prismjs/rose-pine-dawn.theme.css?inline'
import monokaiProPrismTheme from '../themes/prismjs/monokai-pro.theme.css?inline'
import synthwave84PrismTheme from '../themes/prismjs/synthwave-84.theme.css?inline'
import solarizedDarkPrismTheme from '../themes/prismjs/solarized-dark.theme.css?inline'
import solarizedLightPrismTheme from '../themes/prismjs/solarized-light.theme.css?inline'
import palenightPrismTheme from '../themes/prismjs/palenight.theme.css?inline'
import kanagawaPrismTheme from '../themes/prismjs/kanagawa.theme.css?inline'
import everforestDarkPrismTheme from '../themes/prismjs/everforest-dark.theme.css?inline'
import everforestLightPrismTheme from '../themes/prismjs/everforest-light.theme.css?inline'
import ayuDarkPrismTheme from '../themes/prismjs/ayu-dark.theme.css?inline'
import ayuMiragePrismTheme from '../themes/prismjs/ayu-mirage.theme.css?inline'
import ayuLightPrismTheme from '../themes/prismjs/ayu-light.theme.css?inline'
import horizonDarkPrismTheme from '../themes/prismjs/horizon-dark.theme.css?inline'
import oxocarbonDarkPrismTheme from '../themes/prismjs/oxocarbon-dark.theme.css?inline'
import nightfoxPrismTheme from '../themes/prismjs/nightfox.theme.css?inline'
import cyberdreamPrismTheme from '../themes/prismjs/cyberdream.theme.css?inline'
import graphitePrismTheme from '../themes/prismjs/graphite.theme.css?inline'
import ulyssesPrismTheme from '../themes/prismjs/ulysses.theme.css?inline'

export const dark = (): string => {
  return darkTheme + '\n' + darkPrismTheme
}

export const graphite = (): string => {
  return graphiteTheme + '\n' + graphitePrismTheme
}

export const materialDark = (): string => {
  return materialDarkTheme + '\n' + darkPrismTheme
}

export const oneDark = (): string => {
  return oneDarkTheme + '\n' + oneDarkPrismTheme
}

export const ulysses = (): string => {
  return ulyssesTheme + '\n' + ulyssesPrismTheme
}

export const dracula = (): string => {
  return draculaTheme + '\n' + draculaPrismTheme
}

export const nord = (): string => {
  return nordTheme + '\n' + nordPrismTheme
}

export const catppuccinMocha = (): string => {
  return catppuccinMochaTheme + '\n' + catppuccinMochaPrismTheme
}

export const gruvboxDark = (): string => {
  return gruvboxDarkTheme + '\n' + gruvboxDarkPrismTheme
}

export const tokyoNight = (): string => {
  return tokyoNightTheme + '\n' + tokyoNightPrismTheme
}

export const tokyoNightStorm = (): string => {
  return tokyoNightStormTheme + '\n' + tokyoNightStormPrismTheme
}

export const solarizedDark = (): string => {
  return solarizedDarkTheme + '\n' + solarizedDarkPrismTheme
}

export const ayuDark = (): string => {
  return ayuDarkTheme + '\n' + ayuDarkPrismTheme
}

export const ayuMirage = (): string => {
  return ayuMirageTheme + '\n' + ayuMiragePrismTheme
}

export const everforestDark = (): string => {
  return everforestDarkTheme + '\n' + everforestDarkPrismTheme
}

export const rosePine = (): string => {
  return rosePineTheme + '\n' + rosePinePrismTheme
}

export const rosePineMoon = (): string => {
  return rosePineMoonTheme + '\n' + rosePineMoonPrismTheme
}

export const monokaiPro = (): string => {
  return monokaiProTheme + '\n' + monokaiProPrismTheme
}

export const synthwave84 = (): string => {
  return synthwave84Theme + '\n' + synthwave84PrismTheme
}

export const horizonDark = (): string => {
  return horizonDarkTheme + '\n' + horizonDarkPrismTheme
}

export const palenight = (): string => {
  return palenightTheme + '\n' + palenightPrismTheme
}

export const oxocarbonDark = (): string => {
  return oxocarbonDarkTheme + '\n' + oxocarbonDarkPrismTheme
}

export const kanagawa = (): string => {
  return kanagawaTheme + '\n' + kanagawaPrismTheme
}

export const nightfox = (): string => {
  return nightfoxTheme + '\n' + nightfoxPrismTheme
}

export const cyberdream = (): string => {
  return cyberdreamTheme + '\n' + cyberdreamPrismTheme
}

export const catppuccinLatte = (): string => {
  return catppuccinLatteTheme + '\n' + catppuccinLattePrismTheme
}

export const gruvboxLight = (): string => {
  return gruvboxLightTheme + '\n' + gruvboxLightPrismTheme
}

export const tokyoNightLight = (): string => {
  return tokyoNightLightTheme + '\n' + tokyoNightLightPrismTheme
}

export const solarizedLight = (): string => {
  return solarizedLightTheme + '\n' + solarizedLightPrismTheme
}

export const ayuLight = (): string => {
  return ayuLightTheme + '\n' + ayuLightPrismTheme
}

export const everforestLight = (): string => {
  return everforestLightTheme + '\n' + everforestLightPrismTheme
}

export const rosePineDawn = (): string => {
  return rosePineDawnTheme + '\n' + rosePineDawnPrismTheme
}
