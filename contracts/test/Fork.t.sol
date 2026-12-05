// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;
import {ArisanGuard, IERC20} from "../src/ArisanGuard.sol";
interface Vm2 { function prank(address) external; function warp(uint256) external; }
interface IERC20x is IERC20 { function approve(address,uint256) external returns (bool); }
/// Run: forge test --fork-url https://rpc-test.qday.info --match-contract ForkTest
contract ForkTest {
    Vm2 constant vm = Vm2(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    address constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address constant WHALE = 0x94ef5dB164e7BBf4149e298c5588C035Ea8E9C05; // largest holder, fork only
    function testRealTusd8Rotation() public {
        IERC20x token = IERC20x(TUSD8);
        ArisanGuard guard = new ArisanGuard(TUSD8);
        address[3] memory who = [address(0xA11CE), address(0xB0B), address(0xCAFE)];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(WHALE); require(token.transfer(who[i], 100_000_000), "fund");
            vm.prank(who[i]); token.approve(address(guard), type(uint256).max);
        }
        vm.prank(who[0]); uint256 id = guard.createCircle(10_000_000, 3, 7 days);
        for (uint256 i = 0; i < 3; i++) { vm.prank(who[i]); guard.join(id); }
        for (uint256 r = 0; r < 3; r++) {
            for (uint256 i = 0; i < 3; i++) { vm.prank(who[i]); guard.contribute(id); }
            guard.payout(id);
        }
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(who[i]); guard.claimDeposit(id);
            require(token.balanceOf(who[i]) >= 100_000_000, "whole");
        }
        require(token.balanceOf(address(guard)) == 0, "empty");
    }
}
