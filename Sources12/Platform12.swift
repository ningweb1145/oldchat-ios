//
//  Platform12.swift
//  少量平台差异收敛在这里：iOS 上取 UIDevice，非 Apple 平台（本地类型检查用）给固定值。
//

import Foundation

#if canImport(UIKit)
import UIKit

func oc12DeviceModel() -> String {
    let model = UIDevice.current.model
    return model.isEmpty ? "iPhone" : model
}

func oc12OSVersion() -> String {
    "iOS \(UIDevice.current.systemVersion)"
}
#else
func oc12DeviceModel() -> String { "iPhone" }
func oc12OSVersion() -> String { "iOS 12.0" }
#endif
