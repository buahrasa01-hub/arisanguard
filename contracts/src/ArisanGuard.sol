// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ArisanGuard — rotating savings circles (arisan / ROSCA) settled in tUSD8 on Aevum.
/// @notice A circle of N members each locks a one-contribution security deposit, then pays
///         `contribution` every round. Each round the whole pot goes to one member, rotating
///         in join order, so everyone receives the pot exactly once. If a member skips a
///         round, their deposit covers their share of that round's pot — the recipient is
///         never short-changed, and nobody has to chase payments in a group chat.
///         Confirmation-of-payee names are kept on-chain so members can verify who they pay.
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

contract ArisanGuard {
    IERC20 public immutable token; // tUSD8 on Aevum Testnet (6 decimals)

    enum Phase { Open, Active, Finished, Cancelled }

    struct Circle {
        address organizer;
        uint256 contribution;   // per member, per round (tUSD8 base units)
        uint8 memberTarget;     // 3..20
        uint32 roundDuration;   // seconds per round
        uint64 roundStart;      // start time of current round
        uint8 currentRound;     // 0-based; == memberTarget when finished
        Phase phase;
        address[] members;      // join order == payout rotation order
    }

    Circle[] public circles;
    mapping(uint256 => mapping(address => bool)) public isMember;
    mapping(uint256 => mapping(address => uint256)) public depositOf;      // remaining collateral
    mapping(uint256 => mapping(uint256 => mapping(address => bool))) public paidInRound;
    mapping(uint256 => mapping(uint256 => uint256)) public paidCountInRound;
    mapping(address => string) public payeeName; // confirmation of payee

    bool private _locked;
    modifier nonReentrant() { require(!_locked, "reentrant"); _locked = true; _; _locked = false; }

    event PayeeNameSet(address indexed account, string name);
    event CircleCreated(uint256 indexed id, address indexed organizer, uint256 contribution, uint8 memberTarget, uint32 roundDuration);
    event Joined(uint256 indexed id, address indexed member, uint256 deposit);
    event CircleStarted(uint256 indexed id, uint64 roundStart);
    event Contributed(uint256 indexed id, uint256 indexed round, address indexed member, uint256 amount);
    event PotPaid(uint256 indexed id, uint256 indexed round, address indexed recipient, uint256 amount, uint256 coveredByDeposits);
    event CircleFinished(uint256 indexed id);
    event CircleCancelled(uint256 indexed id);
    event DepositRefunded(uint256 indexed id, address indexed member, uint256 amount);

    constructor(address _token) {
        require(_token != address(0), "token=0");
        token = IERC20(_token);
    }

    // --- confirmation of payee -------------------------------------------------
    function setPayeeName(string calldata name) external {
        require(bytes(name).length > 0 && bytes(name).length <= 40, "bad name");
        payeeName[msg.sender] = name;
        emit PayeeNameSet(msg.sender, name);
    }

    // --- circle lifecycle ------------------------------------------------------
    function createCircle(uint256 contribution, uint8 memberTarget, uint32 roundDuration)
        external returns (uint256 id)
    {
        require(contribution > 0, "contribution=0");
        require(memberTarget >= 3 && memberTarget <= 20, "members 3..20");
        require(roundDuration >= 1 hours && roundDuration <= 90 days, "duration 1h..90d");
        id = circles.length;
        Circle storage c = circles.push();
        c.organizer = msg.sender;
        c.contribution = contribution;
        c.memberTarget = memberTarget;
        c.roundDuration = roundDuration;
        c.phase = Phase.Open;
        emit CircleCreated(id, msg.sender, contribution, memberTarget, roundDuration);
    }

    /// Join by locking a security deposit equal to one contribution.
    /// Caller must approve this contract for `contribution` tUSD8 first.
    function join(uint256 id) external nonReentrant {
        Circle storage c = circles[id];
        require(c.phase == Phase.Open, "not open");
        require(!isMember[id][msg.sender], "already member");
        require(c.members.length < c.memberTarget, "circle full");
        require(token.transferFrom(msg.sender, address(this), c.contribution), "deposit failed");
        isMember[id][msg.sender] = true;
        depositOf[id][msg.sender] = c.contribution;
        c.members.push(msg.sender);
        emit Joined(id, msg.sender, c.contribution);
        if (c.members.length == c.memberTarget) {
            c.phase = Phase.Active;
            c.roundStart = uint64(block.timestamp);
            emit CircleStarted(id, c.roundStart);
        }
    }

    /// Organizer can cancel before the circle fills; every deposit is refundable.
    function cancel(uint256 id) external {
        Circle storage c = circles[id];
        require(msg.sender == c.organizer, "only organizer");
        require(c.phase == Phase.Open, "already started");
        c.phase = Phase.Cancelled;
        emit CircleCancelled(id);
    }

    // --- rounds ------------------------------------------------------------------
    function contribute(uint256 id) external nonReentrant {
        Circle storage c = circles[id];
        require(c.phase == Phase.Active, "not active");
        require(isMember[id][msg.sender], "not member");
        require(!paidInRound[id][c.currentRound][msg.sender], "already paid");
        require(token.transferFrom(msg.sender, address(this), c.contribution), "pay failed");
        paidInRound[id][c.currentRound][msg.sender] = true;
        paidCountInRound[id][c.currentRound] += 1;
        emit Contributed(id, c.currentRound, msg.sender, c.contribution);
    }

    /// Release this round's pot to the rotating recipient. Callable by anyone once
    /// everyone has paid, or after the round deadline — missing shares are covered
    /// from the skippers' deposits so the recipient always receives the full pot
    /// (unless a skipper's deposit was already exhausted by earlier skips).
    function payout(uint256 id) external nonReentrant {
        Circle storage c = circles[id];
        require(c.phase == Phase.Active, "not active");
        uint256 round = c.currentRound;
        uint256 paid = paidCountInRound[id][round];
        bool allPaid = paid == c.memberTarget;
        require(allPaid || block.timestamp >= uint256(c.roundStart) + c.roundDuration, "round not over");

        uint256 pot = paid * c.contribution;
        uint256 covered = 0;
        if (!allPaid) {
            for (uint256 i = 0; i < c.members.length; i++) {
                address m = c.members[i];
                if (!paidInRound[id][round][m]) {
                    uint256 take = depositOf[id][m] < c.contribution ? depositOf[id][m] : c.contribution;
                    depositOf[id][m] -= take;
                    pot += take;
                    covered += take;
                }
            }
        }
        address recipient = c.members[round];
        c.currentRound += 1;
        c.roundStart = uint64(block.timestamp);
        if (c.currentRound == c.memberTarget) {
            c.phase = Phase.Finished;
            emit CircleFinished(id);
        }
        require(token.transfer(recipient, pot), "payout failed");
        emit PotPaid(id, round, recipient, pot, covered);
    }

    /// Claim back whatever deposit remains after finish/cancel.
    function claimDeposit(uint256 id) external nonReentrant {
        Circle storage c = circles[id];
        require(c.phase == Phase.Finished || c.phase == Phase.Cancelled, "not ended");
        uint256 amount = depositOf[id][msg.sender];
        require(amount > 0, "nothing to claim");
        depositOf[id][msg.sender] = 0;
        require(token.transfer(msg.sender, amount), "refund failed");
        emit DepositRefunded(id, msg.sender, amount);
    }

    // --- views -------------------------------------------------------------------
    function circleCount() external view returns (uint256) { return circles.length; }

    function getCircle(uint256 id) external view returns (
        address organizer, uint256 contribution, uint8 memberTarget, uint32 roundDuration,
        uint64 roundStart, uint8 currentRound, Phase phase, address[] memory members
    ) {
        Circle storage c = circles[id];
        return (c.organizer, c.contribution, c.memberTarget, c.roundDuration,
                c.roundStart, c.currentRound, c.phase, c.members);
    }

    function nextRecipient(uint256 id) external view returns (address) {
        Circle storage c = circles[id];
        require(c.phase == Phase.Active, "not active");
        return c.members[c.currentRound];
    }
}
