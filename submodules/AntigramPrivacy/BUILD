load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@build_bazel_rules_apple//apple:ios.bzl", "ios_unit_test")
load("@build_bazel_rules_apple//apple/testing/default_runner:ios_test_runner.bzl", "ios_test_runner")

swift_library(
    name = "AntigramPrivacy",
    module_name = "AntigramPrivacy",
    srcs = glob(["Sources/**/*.swift"]),
    copts = ["-warnings-as-errors"],
    deps = [
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/Display:Display",
        "//submodules/PasscodeCore:PasscodeCore",
    ],
    sdk_frameworks = [
        "Security",
    ],
    linkopts = [
        "-framework", "Security",
    ],
    visibility = ["//visibility:public"],
)

swift_library(
    name = "AntigramPrivacyTestsLib",
    testonly = True,
    srcs = ["Tests/AntigramPrivacyTests.swift"],
    deps = [
        ":AntigramPrivacy",
    ],
)

ios_test_runner(
    name = "AntigramPrivacyTestRunner",
    device_type = "iPhone 17",
    os_version = "26.5",
)

ios_unit_test(
    name = "AntigramPrivacyTests",
    minimum_os_version = "15.0",
    runner = ":AntigramPrivacyTestRunner",
    deps = [
        ":AntigramPrivacyTestsLib",
    ],
)
