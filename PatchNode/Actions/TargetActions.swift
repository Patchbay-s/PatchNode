import Foundation
import PatchNodeCore
import ProxmoxKit
import DockerKit

// The actions on a VM, LXC or container, shared by their detail screens and the
// quick actions: sent once, never retried, and followed until they end.

extension ServiceStore where Snapshot == ProxmoxServiceSnapshot, Inventory == ProxmoxInventory {
    /// POST once, then follow the task until it ends.
    func perform(_ action: ProxmoxGuestAction, on target: ProxmoxActionTarget) async -> ActionOutcome {
        do {
            // Always the client of the service the resource came from.
            guard let sent = try await target.perform(action, clients: { [self] id in await self.client(for: id) }) else {
                return .failed(String(localized: "The service is unavailable or paused; nothing was sent."))
            }
            let result = try await sent.client.waitForTask(node: target.node, upid: sent.upid)
            return result.succeeded
                ? .succeeded(String(localized: "Completed (\(result.exitStatus ?? "OK"))."))
                : .failed(String(localized: "The task failed: \(result.exitStatus ?? "unknown error")."))
        } catch ServiceProviderError.forbidden {
            return .failed(String(localized: "Insufficient rights: the token needs the VM.PowerMgmt privilege (e.g. the roles PVEAuditor,PatchNodePower on /vms, for the user and the token) to act on VMs and containers."))
        } catch ServiceProviderError.unauthorized {
            return .failed(String(localized: "The token was rejected."))
        } catch ProxmoxActionError.taskTimedOut {
            return .failed(String(localized: "Still running after 2 minutes. Check Recent tasks for the result."))
        } catch is CancellationError {
            return .failed(String(localized: "Follow-up interrupted; the action may still complete. Check Recent tasks."))
        } catch {
            let reason = ServiceLoadState(error: error).message ?? String(localized: "unexpected response")
            return .failed(String(localized: "The action failed: \(reason)."))
        }
    }
}

extension ServiceStore where Snapshot == DockerServiceSnapshot, Inventory == DockerInventory {
    /// POST once; a stop or restart that outlasts the timeout is confirmed by
    /// reading the container's state.
    func perform(_ action: DockerContainerAction, on host: DockerHost, containerID: String, serviceID: UUID) async -> ActionOutcome {
        guard let client = await client(for: serviceID) else {
            return .failed(String(localized: "The service is unavailable or paused; nothing was sent."))
        }
        let sentAt = Date.now
        do {
            return switch try await client.perform(action, on: host, containerID: containerID) {
            case .done: .succeeded(String(localized: "Done."))
            case .alreadyInState: .succeeded(String(localized: "Already in that state."))
            }
        } catch ServiceProviderError.unreachable where action != .start {
            // Stop/restart answer only once the container has stopped: a timeout
            // here usually means "still stopping". Check its state, don't resend.
            let confirmed = (try? await client.confirm(action, on: host, containerID: containerID, since: sentAt)) ?? false
            return confirmed
                ? .succeeded(String(localized: "Done (confirmed by reading the container's state)."))
                : .failed(String(localized: "No answer in time; the action may still complete. Pull to refresh in a moment."))
        } catch ServiceProviderError.forbidden {
            return .failed(String(localized: "Actions are disabled on this service (read-only socket proxy with POST=0, or a user without the right)."))
        } catch ServiceProviderError.unauthorized {
            reportRejectedToken(for: serviceID, state: .unauthorized)
            return .failed(String(localized: "The token was rejected."))
        } catch ServiceProviderError.unexpectedStatus(404) {
            return .failed(String(localized: "This container no longer exists."))
        } catch {
            let reason = ServiceLoadState(error: error).message ?? String(localized: "unexpected response")
            return .failed(String(localized: "The action failed: \(reason)."))
        }
    }
}
