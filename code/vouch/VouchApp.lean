import LeanNative.Native
import VouchApp.App

/-! Root entry module for `build-ios` (`APP_ROOT=VouchApp`): registers `VouchApp.app` with the native shell. -/

initialize LeanNative.Native.register VouchApp.app
