// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ArisanGuard} from "../src/ArisanGuard.sol";

contract MockUSD8 {
    string public name = "tUSD8";
    uint8 public decimals = 6;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) {
        require(balanceOf[msg.sender] >= a, "bal"); balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
    function transferFrom(address f, address to, uint256 a) external returns (bool) {
        require(balanceOf[f] >= a && allowance[f][msg.sender] >= a, "allow");
        allowance[f][msg.sender] -= a; balanceOf[f] -= a; balanceOf[to] += a; return true;
    }
}

interface Vm { function prank(address) external; function warp(uint256) external; function expectRevert() external; }

contract ArisanGuardTest {
    Vm constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    MockUSD8 token; ArisanGuard guard;
    address A = address(0xA11CE); address B = address(0xB0B); address C = address(0xCAFE);
    uint256 constant CONTRIB = 10_000_000; // 10 tUSD8

    function setUp() public {
        token = new MockUSD8();
        guard = new ArisanGuard(address(token));
        address[3] memory who = [A, B, C];
        for (uint256 i = 0; i < 3; i++) {
            token.mint(who[i], 100_000_000);
            vm.prank(who[i]); token.approve(address(guard), type(uint256).max);
        }
    }
    function _circle() internal returns (uint256 id) {
        vm.prank(A); id = guard.createCircle(CONTRIB, 3, 7 days);
        vm.prank(A); guard.join(id);
        vm.prank(B); guard.join(id);
        vm.prank(C); guard.join(id); // fills -> Active
    }
    function _payAll(uint256 id) internal {
        vm.prank(A); guard.contribute(id);
        vm.prank(B); guard.contribute(id);
        vm.prank(C); guard.contribute(id);
    }
    function assertEq(uint256 a, uint256 b, string memory m) internal pure { require(a == b, m); }

    function testFullRotationEveryoneGetsPotOnce() public {
        uint256 id = _circle();
        for (uint256 r = 0; r < 3; r++) { _payAll(id); guard.payout(id); }
        // each: -10 deposit -30 contributions +30 pot = 90, then +10 deposit back = 100
        vm.prank(A); guard.claimDeposit(id);
        vm.prank(B); guard.claimDeposit(id);
        vm.prank(C); guard.claimDeposit(id);
        assertEq(token.balanceOf(A), 100_000_000, "A whole");
        assertEq(token.balanceOf(B), 100_000_000, "B whole");
        assertEq(token.balanceOf(C), 100_000_000, "C whole");
        assertEq(token.balanceOf(address(guard)), 0, "contract empty");
    }
    function testSkipperDepositCoversPot() public {
        uint256 id = _circle();
        vm.prank(A); guard.contribute(id);
        vm.prank(B); guard.contribute(id);
        // C skips; deadline passes
        vm.warp(block.timestamp + 7 days + 1);
        uint256 before = token.balanceOf(A);
        guard.payout(id); // round 0 recipient = A, full 30 pot
        assertEq(token.balanceOf(A) - before, 30_000_000, "recipient made whole");
        assertEq(guard.depositOf(id, C), 0, "skipper deposit slashed");
    }
    function testPayoutTooEarlyReverts() public {
        uint256 id = _circle();
        vm.prank(A); guard.contribute(id);
        vm.expectRevert(); guard.payout(id);
    }
    function testDoublePayReverts() public {
        uint256 id = _circle();
        vm.prank(A); guard.contribute(id);
        vm.prank(A); vm.expectRevert(); guard.contribute(id);
    }
    function testCancelRefundsDeposits() public {
        vm.prank(A); uint256 id = guard.createCircle(CONTRIB, 3, 7 days);
        vm.prank(A); guard.join(id);
        vm.prank(B); guard.join(id);
        vm.prank(A); guard.cancel(id);
        vm.prank(A); guard.claimDeposit(id);
        vm.prank(B); guard.claimDeposit(id);
        assertEq(token.balanceOf(A), 100_000_000, "A refunded");
        assertEq(token.balanceOf(B), 100_000_000, "B refunded");
    }
    function testPayeeName() public {
        vm.prank(A); guard.setPayeeName("Sari - Warung Kopi");
        require(keccak256(bytes(guard.payeeName(A))) == keccak256(bytes("Sari - Warung Kopi")), "name");
    }
}
